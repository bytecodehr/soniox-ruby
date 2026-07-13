# frozen_string_literal: true

require "spec_helper"

RSpec.describe "Soniox REST resources" do
  let(:transport) { FakeTransport.new }
  let(:client) { Soniox::Client.new(api_key: "key", transport: transport) }

  it "uploads, paginates, retrieves, and deletes files" do
    transport
      .enqueue_json({id: "f1", filename: "a.raw", size: 3, created_at: "2026-07-13T00:00:00Z"})
      .enqueue_json({files: [{id: "f1", filename: "a.raw", size: 3, created_at: "2026-07-13T00:00:00Z"}], next_page_cursor: "next"})
      .enqueue_json({files: [], next_page_cursor: nil})
      .enqueue(status: 204, body: "")

    uploaded = client.files.upload("abc".b, filename: "a.raw")
    listed = client.files.each(limit: 10).to_a
    client.files.delete(uploaded.id)

    expect(uploaded.id).to eq("f1")
    expect(listed.map(&:id)).to eq(["f1"])
    expect(transport.requests.first.options[:files][:file].first).to eq("a.raw")
    expect(transport.requests[1].options[:params]).to eq(limit: 10)
  end

  it "covers transcription creation, waiting, transcript, and cleanup workflows" do
    transport
      .enqueue_json({id: "t1", status: "queued", model: "stt-async-v5", filename: "a.wav", file_id: "f1", created_at: "2026-07-13T00:00:00Z"})
      .enqueue_json({id: "t1", status: "completed", model: "stt-async-v5", filename: "a.wav", file_id: "f1", created_at: "2026-07-13T00:00:00Z"})
      .enqueue_json({id: "t1", text: "bok", tokens: []})
      .enqueue(status: 204, body: "")
      .enqueue(status: 204, body: "")

    transcript = client.stt.transcribe_and_wait_with_tokens(
      file_id: "f1", config: {language_hints: ["hr"]},
      wait_interval: 0, wait_timeout: 1, delete_after: true
    )

    expect(transcript.text).to eq("bok")
    expect(transport.requests.first.options[:json]).to include(model: "stt-async-v5", file_id: "f1")
  end

  it "builds one-way and two-way translation payloads" do
    response = {id: "t1", status: "queued", model: "stt-async-v5", filename: "a", created_at: "2026-07-13T00:00:00Z"}
    transport.enqueue_json(response).enqueue_json(response)

    client.stt.translate(file_id: "f1", to: "en", source: "hr")
    client.stt.translate(audio_url: "https://example.test/a.wav", between: %w[hr en])

    one_way, two_way = transport.requests.map { |request| request.options[:json] }
    expect(one_way).to include(enable_language_identification: true, language_hints: ["hr"], language_hints_strict: true)
    expect(one_way[:translation]).to eq(type: "one_way", target_language: "en")
    expect(two_way[:translation]).to eq(type: "two_way", language_a: "hr", language_b: "en")
  end

  it "streams TTS bytes and writes them to an IO" do
    transport.enqueue(status: 200, headers: {"content-type" => "audio/basic"}, body: "audio")
    output = StringIO.new

    count = client.tts.generate_to_file(output, text: "Bok", voice: "Matilda", language: "hr",
                                                config: {audio_format: "pcm_mulaw", sample_rate: 8000, speed: 0.9})

    expect(count).to eq(5)
    expect(output.string).to eq("audio")
    expect(transport.requests.first.url).to eq("https://tts-rt.soniox.com/tts")
    expect(transport.requests.first.options[:json]).to include(language: "hr", sample_rate: 8000)
  end

  it "covers model, voice, usage, limits, and auth endpoints" do
    transport
      .enqueue_json({models: []})
      .enqueue_json({models: []})
      .enqueue_json({total: 0})
      .enqueue_json({usage_logs: [], next_page_cursor: nil})
      .enqueue_json({project: {current: {}, limits: {}}, organization: {current: {}, limits: {}}})
      .enqueue_json({api_key: "temporary", expires_at: "2026-07-13T00:05:00Z"})

    expect(client.models.list.models).to eq([])
    expect(client.tts_models.list.models).to eq([])
    expect(client.voices.count.total).to eq(0)
    expect(client.usage_logs.list(start_time: "a", end_time: "b").usage_logs).to eq([])
    expect(client.concurrency_limits.get.project).to be_a(Soniox::Types::Object)
    expect(client.auth.create_temporary_api_key.api_key).to eq("temporary")
  end

  it "covers the cloned voice lifecycle including recompute" do
    voice = {id: "v1", name: "Voice", filename: "voice.wav", created_at: "2026-07-13T00:00:00Z", models: []}
    transport.enqueue_json(voice).enqueue_json(voice).enqueue_json(voice).enqueue(status: 204, body: "")

    created = client.voices.create("voice".b, name: "Voice", filename: "voice.wav")
    fetched = client.voices.get(created.id)
    recomputed = client.voices.recompute(fetched.id, model: "tts-rt-v1")
    client.voices.delete(recomputed.id)

    expect(recomputed.id).to eq("v1")
    expect(transport.requests[2].options[:json]).to eq(model: "tts-rt-v1")
    expect(transport.requests.map(&:method)).to eq(%w[POST GET POST DELETE])
  end
end
