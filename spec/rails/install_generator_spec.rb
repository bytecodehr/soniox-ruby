# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "tmpdir"
require "soniox/generators/soniox/install_generator"

RSpec.describe Soniox::Generators::InstallGenerator do
  it "creates only a non-secret initializer" do
    Dir.mktmpdir("soniox-generator") do |destination|
      described_class.start([], destination_root: destination)

      initializer = File.join(destination, "config/initializers/soniox.rb")
      contents = File.read(initializer)

      expect(contents).to include("Soniox.configure")
      expect(contents).to include("credentials:edit")
      expect(contents).not_to match(/api_key\s*=/)
      expect(Dir.glob(File.join(destination, "**", "*"), File::FNM_DOTMATCH))
        .not_to include(a_string_matching(/credentials|master\.key/))
    end
  end
end
