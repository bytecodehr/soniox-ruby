# frozen_string_literal: true

require "simplecov"

SimpleCov.start do
  enable_coverage :branch
  track_files "lib/**/*.rb"
  add_filter "/spec/"

  # The full suite owns the coverage gate. Matrix jobs intentionally run only
  # spec/rails, so enforcing whole-library coverage in those subprocesses
  # would turn a passing compatibility check into a false failure.
  full_suite = ARGV.none? { |argument| argument.match?(%r{\Aspec(?:/|\z)}) }
  minimum_coverage line: 90, branch: 90 if full_suite
end

require "webmock/rspec"
require "soniox"

WebMock.disable_net_connect!(allow_localhost: false)

Dir[File.expand_path("support/**/*.rb", __dir__)].each { |file| require file }

RSpec.configure do |config|
  config.disable_monkey_patching!
  config.example_status_persistence_file_path = ".rspec_status"
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end
  config.mock_with :rspec do |mocks|
    mocks.verify_partial_doubles = true
  end
  config.order = :random
  Kernel.srand config.seed

  config.after do
    Soniox.reset_configuration!
  end
end
