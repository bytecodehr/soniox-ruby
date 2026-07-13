# frozen_string_literal: true

require "spec_helper"
require "httpx"

RSpec.describe Soniox::Transport::HTTPX do
  # Local fake protocol objects keep this transport spec independent of HTTPX internals.
  # rubocop:disable Lint/ConstantDefinitionInBlock
  RawResponse = Struct.new(:status, :headers, :payload) do
    def to_s = payload.to_s
    def each(&block) = block ? Array(payload).each(&block) : Array(payload).each
  end

  class ScriptedHTTPSession
    attr_reader :requests, :closed

    def initialize(*results)
      @results = results
      @requests = []
      @closed = false
    end

    def request(method, url, **options)
      @requests << [method, url, options]
      result = @results.shift
      raise result if result.is_a?(Exception)

      result
    end

    def close = (@closed = true)
  end
  # rubocop:enable Lint/ConstantDefinitionInBlock

  let(:configuration) do
    Soniox::Configuration.new.tap do |config|
      config.max_retries = 2
      config.max_retry_after = 3
      config.sleeper = ->(seconds) { sleeps << seconds }
    end
  end
  let(:sleeps) { [] }

  def response(status, body = "{}", headers = {})
    RawResponse.new(status, headers, body)
  end

  def transport(session)
    described_class.new(api_key: "offline-secret", configuration: configuration, session: session)
  end

  it "sends bearer authentication, query parameters, and configured timeouts" do
    session = ScriptedHTTPSession.new(response(200, '{"models":[]}'))
    builder = instance_double("HTTPX::Session")
    expect(HTTPX).to receive(:plugin).with(:stream).and_return(builder)
    expect(builder).to receive(:with) do |options|
      expect(options.dig(:headers, "Authorization")).to eq("Bearer offline-secret")
      expect(options.dig(:timeout, :connect_timeout)).to eq(5.0)
      expect(options.dig(:timeout, :read_timeout)).to eq(30.0)
      expect(options.dig(:timeout, :write_timeout)).to eq(30.0)
      session
    end

    result = described_class.new(api_key: "offline-secret", configuration: configuration)
                            .request(:get, "https://offline.test/models", params: {kind: "stt", omitted: nil})

    expect(result.status).to eq(200)
    expect(result.json).to eq("models" => [])
    expect(session.requests.first).to eq([
                                           "GET", "https://offline.test/models", {params: {kind: "stt"}}
                                         ])
  end

  it "encodes multipart IO and compact form fields without leaking the key" do
    session = ScriptedHTTPSession.new(response(200, '{"id":"file-1"}'))
    io = StringIO.new("audio-bytes")

    result = transport(session).request(
      :post,
      "https://offline.test/files",
      data: {client_reference_id: "reference-1", ignored: nil},
      files: {file: ["sample.raw", io, "audio/basic"]}
    )

    expect(result.json).to eq("id" => "file-1")
    form = session.requests.dig(0, 2, :form)
    encoded = HTTPX::Transcoder::Multipart.encode(form).to_s
    expect(encoded).to include('filename="sample.raw"', "audio-bytes", "reference-1")
    expect(encoded).not_to include("ignored", "offline-secret")
  end

  it "streams response chunks without eagerly calling to_s" do
    raw = response(200, %w[first second])
    expect(raw).not_to receive(:to_s)
    session = ScriptedHTTPSession.new(raw)

    result = transport(session).request(:post, "https://offline.test/tts", json: {text: "safe"}, stream: true)

    expect(result.each_chunk.to_a).to eq(%w[first second])
    expect(session.requests.dig(0, 2, :stream)).to be(true)
  end

  it "maps a disconnect while consuming a response stream" do
    raw = response(200, [])
    allow(raw).to receive(:each) do |&block|
      block.call("first")
      raise HTTPX::ConnectionError, "connection lost"
    end
    result = transport(ScriptedHTTPSession.new(raw)).request(
      :post,
      "https://offline.test/tts",
      json: {text: "safe"},
      stream: true
    )

    expect do
      result.each_chunk.to_a
    end.to raise_error(Soniox::ConnectionError) { |error| expect(error.details).to eq("HTTPX::ConnectionError") }
  end

  it "encodes a compact non-multipart form" do
    session = ScriptedHTTPSession.new(response(200))

    transport(session).request(:post, "https://offline.test/form", data: {kept: "yes", omitted: nil})

    expect(session.requests.dig(0, 2, :form)).to eq(kept: "yes")
  end

  it "retries explicit 429 responses for GET using bounded Retry-After seconds" do
    session = ScriptedHTTPSession.new(
      response(429, "{}", "retry-after" => "99"),
      response(200)
    )

    result = transport(session).request(:get, "https://offline.test/models", retry_policy: {max_attempts: 2})

    expect(result.status).to eq(200)
    expect(session.requests.length).to eq(2)
    expect(sleeps).to eq([3])
  end

  it "supports HTTP-date Retry-After and clamps past dates to zero" do
    future = (Time.now + 60).httpdate
    future_session = ScriptedHTTPSession.new(response(429, "{}", "Retry-After" => future), response(200))
    transport(future_session).request(:head, "https://offline.test/models", retry_policy: true)

    past = (Time.now - 60).httpdate
    past_session = ScriptedHTTPSession.new(response(429, "{}", "Retry-After" => past), response(200))
    transport(past_session).request(:get, "https://offline.test/models", retry_policy: true)

    expect(sleeps.first).to eq(3)
    expect(sleeps.last).to eq(0)
  end

  it "never retries POST or an implicit 429 policy" do
    post = ScriptedHTTPSession.new(response(429), response(200))
    get = ScriptedHTTPSession.new(response(429), response(200))

    expect(transport(post).request(:post, "https://offline.test/tts", retry_policy: true).status).to eq(429)
    expect(transport(get).request(:get, "https://offline.test/models").status).to eq(429)
    expect(post.requests.length).to eq(1)
    expect(get.requests.length).to eq(1)
  end

  it "retries only safe pre-connect failures" do
    connect_error = HTTPX::ConnectTimeoutError.new(1, "connect timed out")
    get = ScriptedHTTPSession.new(connect_error, response(200))
    post = ScriptedHTTPSession.new(HTTPX::ConnectionError.new("refused"), response(200))

    expect(transport(get).request(:get, "https://offline.test/models").status).to eq(200)
    expect do
      transport(post).request(:post, "https://offline.test/tts")
    end.to raise_error(Soniox::ConnectionError) { |error| expect(error.details).to eq("HTTPX::ConnectionError") }
    expect(get.requests.length).to eq(2)
    expect(post.requests.length).to eq(1)
  end

  it "does not retry read failures and stops after the configured retry budget" do
    request = Struct.new(:unused).new
    read_error = HTTPX::ReadTimeoutError.new(request, nil, 1)
    read_session = ScriptedHTTPSession.new(read_error, response(200))
    exhausted = ScriptedHTTPSession.new(
      HTTPX::ConnectionError.new("refused"),
      HTTPX::ConnectionError.new("refused"),
      HTTPX::ConnectionError.new("refused")
    )

    expect do
      transport(read_session).request(:get, "https://offline.test/models")
    end.to raise_error(Soniox::ConnectionError)
    expect do
      transport(exhausted).request(:head, "https://offline.test/models")
    end.to raise_error(Soniox::ConnectionError)
    expect(read_session.requests.length).to eq(1)
    expect(exhausted.requests.length).to eq(3)
  end

  it "does not wrap errors already carrying Soniox diagnostics" do
    original = Soniox::ValidationError.new("invalid request")
    session = ScriptedHTTPSession.new(original)

    expect do
      transport(session).request(:get, "https://offline.test/models")
    end.to raise_error(original)
  end

  it "unwraps HTTPX error responses before mapping connection diagnostics" do
    raw = Struct.new(:error).new(HTTPX::ConnectionError.new("offline"))
    session = ScriptedHTTPSession.new(raw)
    instance = transport(session)
    allow(instance).to receive(:error_response?).with(raw).and_return(true)

    expect do
      instance.request(:post, "https://offline.test/tts")
    end.to raise_error(Soniox::ConnectionError) { |error| expect(error.details).to eq("HTTPX::ConnectionError") }
  end

  it "uses zero delay for a non-coercible Retry-After value" do
    session = ScriptedHTTPSession.new(
      response(429, "{}", "Retry-After" => Object.new),
      response(200)
    )

    transport(session).request(:get, "https://offline.test/models", retry_policy: true)

    expect(sleeps).to eq([0])
  end

  it "closes sessions and tolerates transports without close" do
    session = ScriptedHTTPSession.new
    instance = transport(session)
    expect(instance.close).to be(true)
    expect(session.closed).to be(true)

    instance.instance_variable_set(:@session, Object.new)
    expect(instance.close).to be_nil
  end
end
