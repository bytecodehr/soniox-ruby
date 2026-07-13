# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Soniox core edge behavior" do
  describe Soniox::Configuration do
    subject(:configuration) { described_class.new }

    around do |example|
      original = ENV.fetch("SONIOX_API_KEY", nil)
      ENV.delete("SONIOX_API_KEY")
      example.run
    ensure
      original ? ENV["SONIOX_API_KEY"] = original : ENV.delete("SONIOX_API_KEY")
    end

    it "reports every credential source without treating whitespace as configured" do
      expect(configuration.resolved_api_key).to eq([nil, :missing])

      ENV["SONIOX_API_KEY"] = "environment-key"
      expect(configuration.resolved_api_key).to eq(["environment-key", :env])

      configuration.credential_provider = -> { "  " }
      expect(configuration.resolved_api_key).to eq(["environment-key", :env])

      configuration.api_key = " "
      expect(configuration.resolved_api_key).to eq(["environment-key", :env])
    end

    it "accepts all supported absolute endpoint schemes" do
      configuration.api_base_url = "http://api.offline.test/v1"
      configuration.tts_api_base_url = "https://tts.offline.test"
      configuration.websocket_base_url = "ws://stt.offline.test/socket"
      configuration.tts_websocket_base_url = "wss://tts.offline.test/socket"

      expect(configuration.validate!).to equal(configuration)
      expect(configuration.dup).not_to equal(configuration)
    end

    it "rejects relative, malformed, and non-positive endpoint settings" do
      configuration.api_base_url = "/relative"
      expect { configuration.validate! }.to raise_error(Soniox::ValidationError, /absolute/)

      configuration.api_base_url = "http://["
      expect { configuration.validate! }.to raise_error(Soniox::ValidationError, /invalid/)

      configuration.api_base_url = Soniox::Configuration::DEFAULT_API_BASE_URL
      %i[connect_timeout read_timeout write_timeout].each do |attribute|
        configuration.public_send("#{attribute}=", 0)
        expect { configuration.validate! }.to raise_error(Soniox::ValidationError, /#{attribute}/)
        configuration.public_send("#{attribute}=", 1)
      end
    end
  end

  describe Soniox::APIError do
    it "maps every documented status class and preserves structured diagnostics" do
      mapping = {
        400 => Soniox::InvalidRequestError,
        401 => Soniox::AuthenticationError,
        403 => Soniox::AuthenticationError,
        404 => Soniox::NotFoundError,
        409 => Soniox::ConflictError,
        429 => Soniox::RateLimitError,
        500 => Soniox::ServerError,
        599 => Soniox::ServerError,
        418 => Soniox::APIError
      }

      mapping.each do |status, klass|
        response = Soniox::Transport::Response.new(
          status: status,
          headers: {"X-Request-ID" => "header-request"},
          body: JSON.generate(
            error_message: "provider message",
            error_code: "provider_code",
            validation_errors: [{field: "model"}],
            api_key: "must-not-survive"
          )
        )
        error = described_class.from_response(response)

        expect(error).to be_a(klass)
        expect(error.message).to eq("provider message")
        expect(error.error_type).to eq("provider_code")
        expect(error.request_id).to eq("header-request")
        expect(error.details).to eq([{"field" => "model"}])
        expect(error.payload["api_key"]).to eq(Soniox::Redactor::REDACTED)
      end
    end

    it "falls back safely for non-object and malformed responses" do
      array_response = Soniox::Transport::Response.new(status: 422, body: "[]")
      malformed = Soniox::Transport::Response.new(
        status: 502,
        headers: {"X-Request-ID" => "fallback-id"},
        body: "not-json"
      )

      expect(described_class.from_response(array_response).message).to eq("Soniox API request failed")
      error = described_class.from_response(malformed)
      expect(error).to be_instance_of(Soniox::APIError)
      expect(error.status).to eq(502)
      expect(error.request_id).to eq("fallback-id")
    end
  end

  describe Soniox::Types::Value do
    it "supports known, unknown, missing, nested, array, time, and pattern access" do
      value = Soniox::Types::File.new(
        "id" => "file-1",
        "created_at" => "not-a-time",
        "future" => [{"nested" => true}],
        "nullable" => nil
      )

      expect(value[:id]).to eq("file-1")
      expect(value[:missing]).to be_nil
      expect(value.created_at).to eq("not-a-time")
      expect(value.future.first.nested).to be(true)
      expect(value.nullable).to be_nil
      expect(value).to respond_to(:future)
      expect(value).not_to respond_to(:absent)
      expect(value.deconstruct_keys(nil)).to include(id: "file-1", future: value.future)
      expect(value.to_h).to include(created_at: "not-a-time", future: [{nested: true}])
      expect { value.absent }.to raise_error(NoMethodError)
    end

    it "accepts keyword-only values and preserves typed ISO8601 times" do
      value = Soniox::Types::TemporaryApiKey.new(api_key: "temporary", expires_at: "2026-07-13T12:00:00Z")

      expect(value.expires_at).to be_a(Time)
      expect(value.to_h[:expires_at]).to eq("2026-07-13T12:00:00Z")
    end
  end

  describe Soniox::Redactor do
    it "recursively removes secrets and customer content while retaining metadata" do
      input = {
        authorization: "Bearer secret",
        nested: [{webhook_secret: "secret", transcript: "customer words", status: "ok"}]
      }

      expect(described_class.call(input)).to eq(
        authorization: "[REDACTED]",
        nested: [{webhook_secret: "[REDACTED]", transcript: "[REDACTED]", status: "ok"}]
      )
      expect(described_class.call({text: "allowed"}, redact_content: false)).to eq(text: "allowed")
      expect(described_class.call("plain")).to eq("plain")
    end
  end

  describe Soniox::Client do
    # rubocop:disable Lint/ConstantDefinitionInBlock
    class InstrumenterObject
      attr_reader :events

      def initialize = (@events = [])

      def instrument(name, payload)
        @events << [name, payload]
        yield if block_given?
      end
    end
    # rubocop:enable Lint/ConstantDefinitionInBlock

    it "rejects missing credentials and unknown overrides" do
      configuration = Soniox::Configuration.new

      expect do
        described_class.new(configuration: configuration, transport: FakeTransport.new)
      end.to raise_error(Soniox::ValidationError, /api_key/)
      expect do
        described_class.new(api_key: "key", configuration: configuration, transport: FakeTransport.new, unknown: true)
      end.to raise_error(ArgumentError, /unknown client option/)
    end

    it "applies non-nil overrides and resolves configuration credentials" do
      configuration = Soniox::Configuration.new
      configuration.api_key = "configuration-key"
      client = described_class.new(
        configuration: configuration,
        transport: FakeTransport.new,
        api_base_url: "https://custom.offline.test/v2",
        read_timeout: nil
      )

      expect(client.credential_source).to eq(:config)
      expect(client.api_base_url).to eq("https://custom.offline.test/v2")
      expect(client.configuration.read_timeout).to eq(30.0)
    end

    it "accepts hash transport responses and absolute request URLs" do
      transport = Class.new do
        attr_reader :received

        def request(method, url, **options)
          @received = [method, url, options]
          {status: 200, headers: {"X-Request-ID" => "hash-response"}, body: '{"ok":true}'}
        end
      end.new
      client = described_class.new(api_key: "key", transport: transport)

      response = client.request(:get, "https://other.offline.test/path")

      expect(response.json).to eq("ok" => true)
      expect(transport.received.first(2)).to eq([:get, "https://other.offline.test/path"])
    end

    it "supports object, callable, and absent instrumenters without exposing content" do
      object = InstrumenterObject.new
      configuration = Soniox::Configuration.new
      configuration.instrumenter = object
      client = described_class.new(api_key: "key", configuration: configuration, transport: FakeTransport.new)

      expect(client.instrument("request.soniox", status: 200) { :result }).to eq(:result)
      expect(client.instrument("request.soniox", status: 204)).to be_nil
      expect(object.events).to eq([
                                    ["request.soniox", {status: 200}],
                                    ["request.soniox", {status: 204}]
                                  ])

      calls = []
      client.configuration.instrumenter = ->(name, payload) { calls << [name, payload] }
      expect(client.instrument("realtime.soniox", provider: "stt") { :called }).to eq(:called)
      expect(calls).to eq([["realtime.soniox", {provider: "stt"}]])

      client.configuration.instrumenter = nil
      expect(client.instrument("none") { :direct }).to eq(:direct)
      expect(client.instrument("none")).to be_nil
    end

    it "instruments API failures with normalized metadata" do
      events = []
      configuration = Soniox::Configuration.new
      configuration.instrumenter = ->(name, payload) { events << [name, payload] }
      transport = FakeTransport.new.enqueue_json(
        {message: "missing", error_type: "not_found", request_id: "request-1"},
        status: 404
      )
      client = described_class.new(api_key: "key", configuration: configuration, transport: transport)

      expect do
        client.request(:get, "/files/12345678-1234-1234-1234-123456789abc")
      end.to raise_error(Soniox::NotFoundError)
      expect(events.last).to match([
                                     "request.soniox",
                                     hash_including(path: "/files/:id", status: 404, error_type: "not_found", request_id: "request-1")
                                   ])
    end

    it "memoizes resources safely across threads and closes around with blocks" do
      transport = FakeTransport.new
      client = described_class.new(api_key: "key", transport: transport)
      resources = 20.times.map { Thread.new { client.files } }.map(&:value)

      expect(resources.uniq.length).to eq(1)
      expect(client.with { |yielded| yielded }).to equal(client)
      expect(transport).to be_closed

      expect do
        described_class.new(api_key: "key", transport: FakeTransport.new).with
      end.to raise_error(ArgumentError, /block required/)
    end

    it "tolerates transports without a close method" do
      transport = Object.new
      client = described_class.new(api_key: "key", transport: transport)

      expect(client.close).to be_nil
    end
  end

  describe Soniox do
    # rubocop:disable Lint/ConstantDefinitionInBlock
    FakeGlobalClient = Struct.new(:closed) do
      def close = self.closed = true
    end

    class ClientInjectingMutex
      def initialize(client)
        @client = client
      end

      def synchronize
        Soniox.instance_variable_set(:@client, @client)
        Soniox.instance_variable_set(:@client_pid, Process.pid)
        yield
      end
    end
    # rubocop:enable Lint/ConstantDefinitionInBlock

    it "does not close a client inherited from another PID and resets the replacement" do
      inherited = FakeGlobalClient.new(false)
      replacement = FakeGlobalClient.new(false)
      described_class.instance_variable_set(:@client, inherited)
      described_class.instance_variable_set(:@client_pid, Process.pid - 1)
      allow(Soniox::Client).to receive(:new).and_return(replacement)

      expect(described_class.client).to equal(replacement)
      expect(inherited.closed).to be(false)

      described_class.reset_client!
      expect(replacement.closed).to be(true)
    ensure
      described_class.reset_configuration!
    end

    it "closes a same-process client when configuration changes" do
      previous = FakeGlobalClient.new(false)
      described_class.instance_variable_set(:@client, previous)
      described_class.instance_variable_set(:@client_pid, Process.pid)
      described_class.instance_variable_set(:@configuration, Soniox::Configuration.new)

      expect(described_class.configure { |config| config.api_key = "new-key" }).to be_a(Soniox::Configuration)
      expect(previous.closed).to be(true)
    ensure
      described_class.reset_configuration!
    end

    it "returns a client initialized by another thread while waiting on the mutex" do
      concurrent = FakeGlobalClient.new(false)
      described_class.instance_variable_set(:@client, nil)
      described_class.instance_variable_set(:@client_pid, nil)
      described_class.instance_variable_set(:@client_mutex, ClientInjectingMutex.new(concurrent))

      expect(described_class.client).to equal(concurrent)
      expect(concurrent.closed).to be(false)
    ensure
      described_class.instance_variable_set(:@client_mutex, Mutex.new)
      described_class.reset_configuration!
    end

    it "resets safely when no global client has been built" do
      described_class.instance_variable_set(:@client, nil)
      described_class.instance_variable_set(:@client_pid, nil)

      expect(described_class.reset_client!).to be_nil
    end
  end
end
