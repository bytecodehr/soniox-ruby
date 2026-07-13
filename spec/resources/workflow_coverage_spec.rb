# frozen_string_literal: true

require "spec_helper"
require "tempfile"

RSpec.describe "Soniox REST workflow coverage" do
  let(:transport) { FakeTransport.new }
  let(:client) { Soniox::Client.new(api_key: "test-key", transport: transport) }

  def transcription(id, status: "completed", file_id: nil)
    {
      id: id,
      status: status,
      model: "stt-async-v5",
      filename: "sample.raw",
      file_id: file_id,
      created_at: "2026-07-13T00:00:00Z"
    }
  end

  it "polls pending STT work and handles cleanup without an uploaded file" do
    transport
      .enqueue_json(transcription("poll", status: "queued"))
      .enqueue_json(transcription("poll"))
      .enqueue_json(transcription("destroy"))
      .enqueue(status: 204, body: "")

    expect(client.stt.wait("poll", interval: 0).status).to eq("completed")
    expect(client.stt.destroy("destroy")).to be_nil
    expect(transport.requests.map(&:method)).to eq(%w[GET GET GET DELETE])
  end

  it "covers every translate convenience workflow and preserves typed config" do
    transport
      .enqueue_json(transcription("url"))
      .enqueue_json(transcription("file_id"))
      .enqueue_json(transcription("file"))
      .enqueue_json(transcription("generic", status: "queued"))
      .enqueue_json(transcription("generic"))
      .enqueue_json(transcription("tokenized", status: "queued"))
      .enqueue_json(transcription("tokenized"))
      .enqueue_json({id: "tokenized", text: "hello", tokens: []})

    typed_config = Soniox::Types::TranscriptionConfig.new(enable_speaker_diarization: true)
    expect(client.stt.translate_from_url(audio_url: "https://example.test/a", to: "en", config: typed_config).id)
      .to eq("url")
    expect(client.stt.translate_from_file_id(file_id: "f1", to: "en").id).to eq("file_id")

    transport.requests # keep the upload/create ordering explicit below
    upload_transport = FakeTransport.new
                                    .enqueue_json({
                                                    id: "f2", filename: "a.raw", size: 5, created_at: "2026-07-13T00:00:00Z"
                                                  })
                                    .enqueue_json(transcription("file", file_id: "f2"))
    upload_client = Soniox::Client.new(api_key: "key", transport: upload_transport)
    expect(upload_client.stt.translate_from_file(file: "audio".b, to: "en").id).to eq("file")

    expect(client.stt.translate(file_id: "f3", to: "en").id).to eq("file")
    expect(client.stt.translate_and_wait(
      file_id: "f4", to: "en", wait_interval_sec: 0, wait_timeout_sec: 1
    ).id).to eq("generic")
    expect(client.stt.translate_and_wait_with_tokens(
      file_id: "f5", to: "en", wait_interval_sec: 0, wait_timeout_sec: 1
    ).text).to eq("hello")

    first_translation = transport.requests.first.options.fetch(:json)
    expect(first_translation).to include(
      enable_speaker_diarization: true,
      enable_language_identification: true
    )
  end

  it "covers non-source translation and two-way validation short circuits" do
    transport.enqueue_json(transcription("one-way"))
    payload = client.stt.translate(file_id: "f1", to: "en")

    expect(payload.id).to eq("one-way")
    expect(transport.requests.first.options.dig(:json, :translation)).to eq(
      type: "one_way", target_language: "en"
    )
    expect { client.stt.translate(file_id: "f", between: Object.new) }
      .to raise_error(Soniox::ValidationError, /two language codes/)
    expect { client.stt.translate(file_id: "f", between: %w[hr english]) }
      .to raise_error(Soniox::ValidationError, /ISO 639-1/)
  end

  it "uses wait aliases without cleanup and cleans a transcript with no file" do
    transport
      .enqueue_json(transcription("plain", status: "queued"))
      .enqueue_json(transcription("plain"))
      .enqueue_json(transcription("tokens"))
      .enqueue_json(transcription("tokens"))
      .enqueue_json({id: "tokens", text: "text", tokens: []})
      .enqueue(status: 204, body: "")

    expect(client.stt.transcribe_and_wait(
      file_id: "f1", wait_interval_sec: 0, wait_timeout_sec: 1
    ).id).to eq("plain")
    expect(client.stt.transcribe_and_wait_with_tokens(
      file_id: "f2", delete_after: true, wait_interval_sec: 0
    ).text).to eq("text")
    expect(transport.requests.last.method).to eq("DELETE")
  end

  it "validates REST identifiers, limits, config input, and malformed JSON" do
    expect { client.files.list(limit: 0) }.to raise_error(Soniox::ValidationError, /limit/)
    expect { client.voices.list(limit: 1001) }.to raise_error(Soniox::ValidationError, /limit/)
    expect { client.files.get(" ") }.to raise_error(Soniox::ValidationError, /file_id/)
    expect { client.stt.get_transcript(nil) }.to raise_error(Soniox::ValidationError, /transcription_id/)
    expect { client.stt.create(file_id: "f", config: Object.new) }
      .to raise_error(Soniox::ValidationError, /config must be/)

    malformed = FakeTransport.new.enqueue(status: 200, body: "not-json")
    malformed_client = Soniox::Client.new(api_key: "key", transport: malformed)
    expect { malformed_client.models.list }
      .to raise_error(Soniox::APIError, /invalid JSON/) { |error| expect(error.status).to eq(200) }
  end

  it "generates REST TTS bytes and writes a streamed response to a path" do
    transport
      .enqueue(status: 200, headers: {"content-type" => "audio/basic"}, body: "generated")
      .enqueue(status: 200, headers: {"content-type" => "audio/basic"}, body: "written")

    expect(client.tts.generate(text: "Bok", voice: "Matilda", language: "hr")).to eq("generated")
    Tempfile.create(["tts-output", ".raw"]) do |file|
      path = file.path
      file.close

      expect(client.tts.generate_to_file(
               path,
               text: "Bok",
               language: "hr",
               config: {"audio_format" => "pcm_mulaw", "sample_rate" => 8000, "speed" => 0.9}
             )).to eq(7)
      expect(File.binread(path)).to eq("written")
    end
  end

  it "rejects every invalid REST TTS input branch" do
    invalid_calls = [
      -> { client.tts.generate(text: "", voice: "voice", language: "hr") },
      -> { client.tts.generate(text: "x" * 5001, voice: "voice", language: "hr") },
      -> { client.tts.generate(text: "text", voice: "", language: "hr") },
      -> { client.tts.generate(text: "text", voice: "voice", language: "") },
      -> { client.tts.generate(text: "text", voice: "voice", language: "hr", audio_format: "raw") },
      -> { client.tts.generate(text: "text", voice: "voice", language: "hr", sample_rate: 12_345) },
      -> { client.tts.generate(text: "text", voice: "voice", language: "hr", bitrate: 12_345) },
      -> { client.tts.generate(text: "text", voice: "voice", language: "hr", config: {speed: 2.0}) },
      -> { client.tts.generate(text: "text", voice: "voice", language: "hr", sample_rate: "invalid") }
    ]

    invalid_calls.each do |call|
      expect(&call).to raise_error(Soniox::ValidationError)
    end
    expect(transport.requests).to be_empty
  end
end
