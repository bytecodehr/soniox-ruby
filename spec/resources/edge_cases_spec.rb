# frozen_string_literal: true

require "spec_helper"
require "pathname"
require "tempfile"

RSpec.describe "Soniox resource edge cases" do
  let(:transport) { FakeTransport.new }
  let(:client) { Soniox::Client.new(api_key: "test-key", transport: transport) }

  def file_payload(id = "f1")
    {id: id, filename: "sample.raw", size: 4, created_at: "2026-07-13T00:00:00Z"}
  end

  def transcription_payload(id = "t1", status: "completed", file_id: nil)
    {
      id: id,
      status: status,
      model: "stt-async-v5",
      filename: "sample.raw",
      file_id: file_id,
      created_at: "2026-07-13T00:00:00Z"
    }
  end

  def not_found
    {status_code: 404, error_type: "not_found", message: "missing", request_id: "req-404"}
  end

  describe Soniox::Resources::FileInput do
    it "normalizes Pathname, path String, binary String, and caller-owned IO inputs" do
      Tempfile.create(["soniox", ".raw"]) do |file|
        file.binmode
        file.write("data")
        file.flush

        pathname_io, pathname_name, pathname_owned = described_class.normalize(Pathname(file.path))
        string_io, string_name, string_owned = described_class.normalize(file.path, filename: "override.raw")
        bytes_io, bytes_name, bytes_owned = described_class.normalize("raw".b)
        caller_io, caller_name, caller_owned = described_class.normalize(file)

        expect([pathname_name, pathname_owned, pathname_io.read]).to eq([File.basename(file.path), true, "data"])
        expect([string_name, string_owned, string_io.read]).to eq(["override.raw", true, "data"])
        expect([bytes_name, bytes_owned, bytes_io.read]).to eq(["upload.bin", true, "raw"])
        expect([caller_name, caller_owned, caller_io]).to eq([File.basename(file.path), false, file])
      ensure
        pathname_io&.close
        string_io&.close
        bytes_io&.close
      end
    end

    it "uses a generic filename for readable IO and rejects invalid or missing inputs" do
      reader = Object.new
      reader.define_singleton_method(:read) { "audio" }

      expect(described_class.normalize(reader)).to eq([reader, "upload.bin", false])
      expect { described_class.normalize(Object.new) }.to raise_error(Soniox::ValidationError, /file must be/)
      expect { described_class.normalize("/definitely/missing/audio.raw") }
        .to raise_error(Soniox::ValidationError, "file does not exist")
    end
  end

  describe "files" do
    it "covers count, get, missing lookup, idempotent deletion, and owned upload cleanup" do
      transport
        .enqueue_json({total: 1, public_api: 1, playground: 0})
        .enqueue_json(file_payload)
        .enqueue_json(not_found, status: 404)
        .enqueue_json(not_found, status: 404)
        .enqueue_json(file_payload("uploaded"))

      expect(client.files.count.total).to eq(1)
      expect(client.files.get("f1").filename).to eq("sample.raw")
      expect(client.files.get_or_nil("missing")).to be_nil
      expect(client.files.delete_if_exists("missing")).to be_nil

      Tempfile.create(["owned", ".raw"]) do |file|
        uploaded = client.files.upload(Pathname(file.path), content_type: "audio/basic")
        expect(uploaded.id).to eq("uploaded")
      end
    end

    it "returns an enumerator, deletes all pages, and rejects a repeated cursor" do
      transport
        .enqueue_json({files: [file_payload], next_page_cursor: "next"})
        .enqueue(status: 204, body: "")
        .enqueue_json({files: [], next_page_cursor: nil})

      expect(client.files.delete_all(limit: 1)).to be_nil
      expect(transport.requests.map(&:method)).to eq(%w[GET DELETE GET])

      cycle_transport = FakeTransport.new
                                     .enqueue_json({files: [file_payload], next_page_cursor: "same"})
                                     .enqueue_json({files: [], next_page_cursor: "same"})
      cycle_client = Soniox::Client.new(api_key: "key", transport: cycle_transport)

      expect(cycle_client.files.each).to be_a(Enumerator)
      expect { cycle_client.files.each.to_a }.to raise_error(Soniox::StateError, /cursor repeated/)
    end
  end

  describe "STT" do
    it "covers count, pagination, missing lookup, and idempotent deletion" do
      transport
        .enqueue_json({total: 1, public_api: 1, playground: 0})
        .enqueue_json({transcriptions: [transcription_payload], next_page_cursor: nil})
        .enqueue_json(not_found, status: 404)
        .enqueue_json(not_found, status: 404)

      expect(client.stt.count.total).to eq(1)
      expect(client.stt.list_all.to_a.map(&:id)).to eq(["t1"])
      expect(client.stt.get_or_none("missing")).to be_nil
      expect(client.stt.delete_if_exists("missing")).to be_nil
    end

    it "deletes and destroys transcription collections including uploaded files" do
      transport
        .enqueue_json({transcriptions: [transcription_payload], next_page_cursor: nil})
        .enqueue(status: 204, body: "")
        .enqueue_json({transcriptions: [transcription_payload("t2", file_id: "f2")], next_page_cursor: nil})
        .enqueue(status: 204, body: "")
        .enqueue(status: 204, body: "")

      expect(client.stt.delete_all).to be_nil
      expect(client.stt.destroy_all).to be_nil
      expect(transport.requests.map(&:url)).to include(
        "https://api.soniox.com/v1/transcriptions/t2",
        "https://api.soniox.com/v1/files/f2"
      )
    end

    it "destroys a single transcription and its file" do
      transport
        .enqueue_json(transcription_payload("t3", file_id: "f3"))
        .enqueue(status: 204, body: "")
        .enqueue(status: 204, body: "")

      expect(client.stt.destroy("t3")).to be_nil
      expect(transport.requests.map(&:method)).to eq(%w[GET DELETE DELETE])
    end

    it "waits with compatibility keyword names and reports invalid intervals and timeouts" do
      transport.enqueue_json(transcription_payload(status: "completed"))
      expect(client.stt.wait("t1", interval_sec: 0, timeout_sec: 1).status).to eq("completed")

      expect { client.stt.wait("t1", interval: -1) }
        .to raise_error(Soniox::ValidationError, /interval must be non-negative/)

      timeout_transport = FakeTransport.new.enqueue_json(transcription_payload(status: "queued"))
      timeout_client = Soniox::Client.new(api_key: "key", transport: timeout_transport)
      expect { timeout_client.stt.wait("t1", interval: 0, timeout: 0) }
        .to raise_error(Timeout::Error, /Timed out/)
    end

    it "supports URL, file ID, and uploaded-file transcription sources" do
      transport
        .enqueue_json(transcription_payload("url"))
        .enqueue_json(transcription_payload("file-id"))
        .enqueue_json(file_payload("uploaded-file"))
        .enqueue_json(transcription_payload("uploaded", file_id: "uploaded-file"))

      expect(client.stt.transcribe(audio_url: "https://example.test/a.raw").id).to eq("url")
      expect(client.stt.transcribe(file_id: "f1").id).to eq("file-id")
      expect(client.stt.transcribe(file: "audio".b, filename: "a.raw").id).to eq("uploaded")

      expect { client.stt.transcribe }.to raise_error(Soniox::ValidationError, /exactly one/)
      expect { client.stt.transcribe(file_id: "f", audio_url: "https://example.test/a") }
        .to raise_error(Soniox::ValidationError, /exactly one/)
      expect { client.stt.create }.to raise_error(Soniox::ValidationError, /exactly one/)
    end

    it "merges webhook and translation settings without duplicating config keywords" do
      transport
        .enqueue_json(file_payload("webhook-file"))
        .enqueue_json(transcription_payload("webhook", file_id: "webhook-file"))
        .enqueue_json(transcription_payload("translated"))

      client.stt.transcribe_file_with_webhook(
        file: "audio".b,
        webhook_url: "https://example.test/hook",
        webhook_auth: {name: "X-Hook", value: "shared-secret"},
        config: {language_hints: ["hr"]}
      )
      client.stt.translate(
        file_id: "f1",
        to: "en",
        source: "hr",
        config: {context: {terms: ["SayTrue"]}, enable_speaker_diarization: true}
      )

      webhook_json = transport.requests.fetch(1).options.fetch(:json)
      translation_json = transport.requests.fetch(2).options.fetch(:json)
      expect(webhook_json).to include(
        webhook_url: "https://example.test/hook",
        webhook_auth_header_name: "X-Hook",
        webhook_auth_header_value: "shared-secret"
      )
      expect(translation_json).to include(
        context: {terms: ["SayTrue"]},
        enable_speaker_diarization: true,
        enable_language_identification: true,
        language_hints: ["hr"],
        language_hints_strict: true
      )
    end

    it "normalizes top-level String config keys and rejects ambiguous collisions" do
      transport.enqueue_json(transcription_payload("normalized"))

      client.stt.translate(
        file_id: "f1",
        to: "en",
        config: {"context" => {"general" => [{"key" => "product", "value" => "SayTrue"}]}}
      )

      payload = transport.requests.last.options.fetch(:json)
      expect(payload).to include(context: {"general" => [{"key" => "product", "value" => "SayTrue"}]})
      expect(payload.keys.select { |key| key.to_s == "translation" }).to eq([:translation])
      expect do
        client.stt.transcribe(file_id: "f1", config: {"language_hints" => ["hr"], language_hints: ["en"]})
      end.to raise_error(Soniox::ValidationError, /duplicate key :language_hints/)
    end

    it "validates translation direction and language codes" do
      expect { client.stt.translate(file_id: "f", to: nil, between: nil) }
        .to raise_error(Soniox::ValidationError, /exactly one/)
      expect { client.stt.translate(file_id: "f", to: "en", between: %w[hr en]) }
        .to raise_error(Soniox::ValidationError, /exactly one/)
      expect { client.stt.translate(file_id: "f", source: "hr", between: %w[hr en]) }
        .to raise_error(Soniox::ValidationError, /source is only valid/)
      expect { client.stt.translate(file_id: "f", to: "eng") }
        .to raise_error(Soniox::ValidationError, /ISO 639-1/)
      expect { client.stt.translate(file_id: "f", between: ["hr"]) }
        .to raise_error(Soniox::ValidationError, /two language codes/)
    end

    it "runs wait-with-transcript and cleans up only when requested" do
      transport
        .enqueue_json(transcription_payload("t9", status: "queued", file_id: "f9"))
        .enqueue_json(transcription_payload("t9", file_id: "f9"))
        .enqueue_json({id: "t9", text: "bok", tokens: []})
        .enqueue(status: 204, body: "")
        .enqueue(status: 204, body: "")

      transcript = client.stt.transcribe_and_wait_with_tokens(
        file_id: "f9", delete_after: true, wait_interval: 0, wait_timeout: 1
      )

      expect(transcript.text).to eq("bok")
      expect(transport.requests.last(2).map(&:method)).to eq(%w[DELETE DELETE])
    end

    it "detects pagination cursor cycles" do
      cycle_transport = FakeTransport.new
                                     .enqueue_json({transcriptions: [], next_page_cursor: "same"})
                                     .enqueue_json({transcriptions: [], next_page_cursor: "same"})
      cycle_client = Soniox::Client.new(api_key: "key", transport: cycle_transport)

      expect(cycle_client.stt.each).to be_a(Enumerator)
      expect { cycle_client.stt.each.to_a }.to raise_error(Soniox::StateError, /cursor repeated/)
    end
  end

  describe "voices, usage, auth, and webhooks" do
    it "covers the complete cloned-voice lifecycle" do
      voice = {
        id: "v1", name: "Demo", filename: "voice.raw",
        created_at: "2026-07-13T00:00:00Z", models: []
      }
      transport
        .enqueue_json(voice)
        .enqueue_json(voice)
        .enqueue_json(voice)
        .enqueue_json({voices: [voice], next_page_cursor: nil})
        .enqueue_json(not_found, status: 404)
        .enqueue(status: 204, body: "")

      expect(client.voices.create("audio".b, name: "Demo").id).to eq("v1")
      expect(client.voices.get("v1").name).to eq("Demo")
      expect(client.voices.recompute("v1", model: "tts-rt-v1").id).to eq("v1")
      expect(client.voices.list_all.to_a.map(&:id)).to eq(["v1"])
      expect(client.voices.get_or_none("missing")).to be_nil
      expect(client.voices.delete("v1")).to be_nil
      expect { client.voices.create("audio".b, name: "") }
        .to raise_error(Soniox::ValidationError, /name is required/)
    end

    it "paginates usage and voices safely and validates usage filters" do
      usage = {id: "u1", end_time: "2026-07-13T00:00:00Z"}
      transport
        .enqueue_json({usage_logs: [usage], next_page_cursor: "next"})
        .enqueue_json({usage_logs: [], next_page_cursor: nil})

      expect(client.usage_logs.list_all(start_time: "start", end_time: "end", limit: 1).to_a.map(&:id)).to eq(["u1"])
      expect { client.usage_logs.list(start_time: "", end_time: "end") }
        .to raise_error(Soniox::ValidationError, /start_time/)
      expect { client.usage_logs.list(start_time: "start", end_time: "") }
        .to raise_error(Soniox::ValidationError, /end_time/)
      expect { client.usage_logs.list(start_time: "start", end_time: "end", sort: "sideways") }
        .to raise_error(Soniox::ValidationError, /invalid sort/)

      cycle_transport = FakeTransport.new
                                     .enqueue_json({voices: [], next_page_cursor: "same"})
                                     .enqueue_json({voices: [], next_page_cursor: "same"})
      cycle_client = Soniox::Client.new(api_key: "key", transport: cycle_transport)
      expect(cycle_client.voices.each).to be_a(Enumerator)
      expect { cycle_client.voices.each.to_a }.to raise_error(Soniox::StateError, /cursor repeated/)
    end

    it "validates temporary-key constraints" do
      expect { client.auth.create_temporary_api_key(usage_type: "unknown") }
        .to raise_error(Soniox::ValidationError, /usage_type/)
      expect { client.auth.create_temporary_api_key(expires_in_seconds: 0) }
        .to raise_error(Soniox::ValidationError, /expires_in_seconds/)
      expect { client.auth.create_temporary_api_key(max_session_duration_seconds: 18_001) }
        .to raise_error(Soniox::ValidationError, /max_session_duration_seconds/)
    end

    it "handles unsigned, explicitly authenticated, malformed, and invalid webhooks" do
      unsigned = Soniox::Resources::Webhooks.new
      expect(unsigned.verify_signature({})).to be(true)
      expect(unsigned.webhook_payload("https://example.test/hook"))
        .to eq(webhook_url: "https://example.test/hook")

      auth = Soniox::Types::WebhookAuth.new(name: "X-Hook", value: "secret")
      expect(unsigned.verify_signature({"X-Hook" => ["secret"]}, auth: auth)).to be(true)
      expect { unsigned.unwrap("not-json") }.to raise_error(Soniox::ValidationError, /Invalid webhook JSON/)
      expect { unsigned.unwrap('{"status":"completed"}') }.to raise_error(Soniox::ValidationError, /id is required/)
      expect { unsigned.unwrap('{"id":"t1","status":"queued"}') }.to raise_error(Soniox::ValidationError, /status/)
      expect { unsigned.webhook_payload("") }.to raise_error(Soniox::ValidationError, /webhook_url/)
    end
  end
end
