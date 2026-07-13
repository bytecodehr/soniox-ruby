# frozen_string_literal: true

require "spec_helper"
require "soniox/realtime/api"

RSpec.describe "Soniox realtime primitives" do
  describe Soniox::Realtime::EventQueue do
    it "supports blocking, timed, enumerable, and idempotent shutdown behavior" do
      queue = described_class.new
      expect(queue.pop(timeout: 0.001)).to be_nil
      expect(queue.push(:first)).to be(true)
      expect(queue.pop).to eq(:first)
      expect(queue << :second).to be(true)
      expect(queue.close).to be(true)
      expect(queue.close).to be(false)
      expect(queue.push(:ignored)).to be(false)
      expect(queue.each.to_a).to eq([:second])
      expect(queue.pop(timeout: 0.001)).to be_nil
    end

    it "returns an enumerator when no consumer block is given" do
      queue = described_class.new
      queue.close

      expect(queue.each).to be_a(Enumerator)
    end
  end

  describe Soniox::Realtime::Event do
    it "deep-freezes all event variants and exposes predicates" do
      source_token = {"text" => "Bok", "meta" => {alternatives: ["bok"]}}
      source_timestamps = {characters: ["B"]}
      source_raw = {"nested" => ["value"], "nil" => nil}
      audio = "audio".b
      event = described_class.new(
        type: :audio,
        tokens: [source_token, "control"],
        audio: audio,
        stream_id: "stream-1",
        timestamps: source_timestamps,
        audio_end: true,
        final_audio_proc_ms: 10,
        total_audio_proc_ms: 20,
        raw: source_raw
      )

      source_token["text"] = "changed"
      audio << "changed"
      expect(event.tokens.first[:text]).to eq("Bok")
      expect(event.tokens.last).to eq("control")
      expect(event.audio).to eq("audio")
      expect(event.audio_end).to be(true)
      expect(event).to be_audio
      expect(event).not_to be_endpoint
      expect(event).not_to be_finished
      expect(event).not_to be_error
      expect(event.raw).to be_frozen
      expect(event.raw["nested"]).to be_frozen
      expect(event.raw["nil"]).to be_nil
      expect(event.timestamps).to be_frozen
    end

    it "recognizes endpoint, terminal, error, and nil-audio events" do
      expect(described_class.new(type: :endpoint)).to be_endpoint
      expect(described_class.new(type: :finished)).to be_finished
      expect(described_class.new(type: :terminated)).to be_finished
      expect(described_class.new(type: :error)).to be_error
      expect(described_class.new(type: :result).audio).to be_nil
    end
  end

  describe Soniox::Realtime::TokenBuffer do
    it "aggregates immutable final and provisional text while hiding control tokens" do
      buffer = described_class.new
      original = {
        text: "Bok ", is_final: true,
        metadata: {alternatives: ["bok"], confidence: 0.9}
      }
      buffer.update([
                      original,
                      {text: "<fin>", is_final: true},
                      {text: "svijete", is_final: false},
                      {text: "<end>", is_final: false}
                    ])
      original[:text] = "changed"

      expect(buffer.final_text).to eq("Bok ")
      expect(buffer.non_final_text).to eq("svijete")
      expect(buffer.text).to eq("Bok svijete")
      expect(buffer.final_tokens).to be_frozen
      expect(buffer.non_final_tokens).to be_frozen
      expect(buffer.tokens).to be_frozen
      expect(buffer.tokens.first.dig(:metadata, :alternatives)).to be_frozen

      buffer.update(nil)
      expect(buffer.final_text).to eq("Bok ")
      expect(buffer.non_final_tokens).to eq([])
    end

    it "rejects malformed tokens" do
      expect { described_class.new.update(["not-an-object"]) }
        .to raise_error(Soniox::RealtimeError, /token must be an object/i)
    end

    it "supports concurrent updates and reads" do
      buffer = described_class.new
      writers = 10.times.map do |index|
        Thread.new { buffer.update([{text: index.to_s, is_final: true}]) }
      end
      readers = 10.times.map { Thread.new { buffer.tokens } }
      (writers + readers).each(&:join)

      expect(buffer.final_tokens.length).to eq(10)
    end
  end

  describe Soniox::Realtime::KeepAlive do
    it "validates construction" do
      expect { described_class.new(interval: 1) }.to raise_error(ArgumentError, /callback/)
      expect { described_class.new(interval: 0) { :tick } }.to raise_error(Soniox::ValidationError, /positive/)
      expect { described_class.new(interval: "invalid") { :tick } }.to raise_error(ArgumentError)
    end

    it "starts once, invokes callbacks, and stops idempotently" do
      calls = Queue.new
      keep_alive = described_class.new(interval: 0.001) { calls << :tick }

      expect(keep_alive.start).to equal(keep_alive)
      expect(keep_alive.start).to equal(keep_alive)
      expect(Timeout.timeout(1) { calls.pop }).to eq(:tick)
      expect(keep_alive.stop).to equal(keep_alive)
      expect(keep_alive.stop).to equal(keep_alive)
    end

    it "stops when a callback fails" do
      called = Queue.new
      keep_alive = described_class.new(interval: 0.001) do
        called << true
        raise "callback failure"
      end

      keep_alive.start
      Timeout.timeout(1) { called.pop }
      expect(keep_alive.stop).to equal(keep_alive)
    end

    it "can stop itself without joining the current thread" do
      holder = {}
      stopped = Queue.new
      holder[:instance] = described_class.new(interval: 0.001) do
        holder.fetch(:instance).stop
        stopped << true
      end

      holder.fetch(:instance).start
      expect(Timeout.timeout(1) { stopped.pop }).to be(true)
      holder.fetch(:instance).stop
    end

    it "can be stopped before it is started" do
      keep_alive = described_class.new(interval: 1) { :tick }
      expect(keep_alive.stop).to equal(keep_alive)
    end
  end
end
