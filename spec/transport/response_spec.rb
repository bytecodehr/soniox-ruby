# frozen_string_literal: true

require "spec_helper"

RSpec.describe Soniox::Transport::Response do
  it "normalizes headers, parses JSON, and yields binary chunks" do
    response = described_class.new(status: 200, headers: {"X-Request-ID" => "req"}, body: '{"ok":true}')

    expect(response).to be_success
    expect(response.header("x-request-id")).to eq("req")
    expect(response.json).to eq("ok" => true)
    expect(response.each_chunk(chunk_size: 4).to_a.join).to eq('{"ok":true}')
  end

  it "lazily aggregates a stream only when body is requested" do
    chunks = %w[one two].each
    response = described_class.new(status: 200, chunks: chunks, body: nil)

    expect(response.body).to eq("onetwo")
    expect(response.body).to eq("onetwo")
    expect(response.each_chunk(chunk_size: 3).to_a).to eq(%w[one two])
  end

  it "treats a consumed one-shot stream as empty" do
    response = described_class.new(status: 200, chunks: ["one"].each, body: nil)

    expect(response.each_chunk.to_a).to eq(["one"])
    expect(response.each_chunk.to_a).to eq([])
    expect(response.body).to eq("")
  end

  it "serializes concurrent lazy body materialization" do
    started = Queue.new
    release = Queue.new
    chunks = Object.new
    chunks.define_singleton_method(:each) do |&block|
      return enum_for(:each) unless block

      started << true
      release.pop
      block.call("audio")
    end
    response = described_class.new(status: 200, chunks: chunks, body: nil)
    first = Thread.new { response.body }
    started.pop
    second = Thread.new { response.body }
    Thread.pass until second.status == "sleep"
    release << true

    expect(first.value).to eq("audio")
    expect(second.value).to eq("audio")
  end
end
