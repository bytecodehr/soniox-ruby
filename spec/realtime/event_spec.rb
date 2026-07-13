# frozen_string_literal: true

require "spec_helper"
require "soniox/realtime/event"

RSpec.describe Soniox::Realtime::Event do
  it "deeply copies and freezes provider-controlled payloads" do
    raw = {"nested" => [{"text" => +"secret"}]}
    timestamps = {"characters" => [+"B"]}
    event = described_class.new(type: :result,
                                tokens: [{text: "Bok", metadata: {languages: ["hr"]}}],
                                timestamps: timestamps, raw: raw)

    raw["nested"].first["text"].replace("changed")
    timestamps["characters"].first.replace("X")

    expect(event.raw.dig("nested", 0, "text")).to eq("secret")
    expect(event.timestamps.dig("characters", 0)).to eq("B")
    expect { event.tokens.first[:metadata][:languages] << "en" }.to raise_error(FrozenError)
    expect { event.raw["nested"].first["text"].replace("x") }.to raise_error(FrozenError)
  end
end
