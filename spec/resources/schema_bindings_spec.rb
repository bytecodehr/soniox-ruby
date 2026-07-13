# frozen_string_literal: true

require "spec_helper"

RSpec.describe "OpenAPI bindings" do
  it "has a Ruby binding for every pinned public operation" do
    schema = JSON.parse(File.read(File.expand_path("../fixtures/soniox/openapi.json", __dir__)))
    operations = schema.fetch("paths").flat_map do |path, methods|
      methods.keys.grep(/\A(?:get|post|put|patch|delete|head)\z/).map { |method| [method, path] }
    end

    expect(Soniox::Resources.binding_errors(operations)).to be_empty
  end

  it "rejects missing resource classes and methods rather than trusting mapping strings" do
    expect(Soniox::Resources.binding_executable?("missing.list")).to be_nil
    expect(Soniox::Resources.binding_executable?("files.missing_method")).to be(false)
    expect(Soniox::Resources.binding_executable?("files.list")).to be(true)
  end
end
