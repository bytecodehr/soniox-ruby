# frozen_string_literal: true

require "spec_helper"
require "rails"
require "soniox/rails"
require_relative "../dummy/config/environment"

RSpec.describe Soniox::Rails do
  around do |example|
    original = Soniox.configuration
    Soniox.instance_variable_set(:@configuration, Soniox::Configuration.new)
    example.run
  ensure
    Soniox.instance_variable_set(:@configuration, original)
  end

  it "resolves Rails credentials lazily before the environment" do
    reads = 0
    credentials = Object.new
    credentials.define_singleton_method(:dig) do |*keys|
      reads += 1
      keys == %i[soniox api_key] ? "rails-secret" : nil
    end
    app = Struct.new(:credentials, :config).new(credentials, Struct.new(:filter_parameters).new([]))

    described_class.install!(app)
    expect(reads).to eq(0)

    expect(Soniox.configuration.resolved_api_key).to eq(["rails-secret", :rails_credentials])
    expect(reads).to eq(1)
  end

  it "boots the Rails dummy app offline and resolves its credential adapter lazily" do
    application = SonioxDummy::Application.instance

    described_class.install!(application)

    expect(Soniox.configuration.resolved_api_key).to eq(
      ["dummy-rails-credential", :rails_credentials]
    )
    expect(WebMock::RequestRegistry.instance.requested_signatures.hash).to be_empty
  end

  it "adds secret parameters to Rails filtering without duplication" do
    filters = [:api_key]
    app = Struct.new(:credentials, :config).new({}, Struct.new(:filter_parameters).new(filters))

    2.times { described_class.install!(app) }

    expect(filters).to include(
      :api_key,
      :soniox_api_key,
      :authorization,
      :webhook_secret,
      :soniox_webhook_secret,
      :webhook_auth_header_value
    )
    expect(filters.count(:api_key)).to eq(1)
  end

  it "preserves the configured logger when Rails has no logger" do
    configured_logger = Soniox.configuration.logger
    allow(Rails).to receive(:logger).and_return(nil)

    described_class.install_logger(Soniox.configuration)

    expect(Soniox.configuration.logger).to equal(configured_logger)
  end

  it "produces an offline doctor report that never contains the credential" do
    Soniox.configuration.api_key = "never-print-this"
    report = described_class::Doctor.new.render

    expect(report).to include("configured", "config", "stt-rt-v5", "tts-rt-v1")
    expect(report).not_to include("never-print-this")
  end

  it "renders an offline report when the Rails version is unavailable" do
    hide_const("Rails::VERSION")

    report = described_class::Doctor.new.report
    rendered = described_class::Doctor.new.render

    expect(report[:rails_version]).to be_nil
    expect(rendered).to include("rails_version", "not loaded")
  end
end
