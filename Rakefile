# frozen_string_literal: true

require "rubygems/package_task"
require "json"
require "rspec/core/rake_task"
require "rubocop/rake_task"
require "yard"

specification = Gem::Specification.load(File.expand_path("soniox-ruby.gemspec", __dir__))
Gem::PackageTask.new(specification) do |package|
  package.need_tar = false
  package.need_zip = false
  package.package_dir = "pkg"
end

RSpec::Core::RakeTask.new(:spec)
RuboCop::RakeTask.new(:rubocop)
YARD::Rake::YardocTask.new(:yard)

desc "Build the gem package without publishing it"
task build: :gem

desc "Run Steep type checking"
task :steep do
  sh "bundle exec steep check"
end

desc "Validate the published RBS interface"
task :rbs do
  sh "bundle exec rbs -I sig validate"
end

Dir[File.expand_path("lib/tasks/**/*.rake", __dir__)].each { |task_file| load task_file }

namespace :soniox do
  namespace :schema do
    desc "Verify that every operation in the pinned OpenAPI fixture has a Ruby binding"
    task :check do
      require_relative "lib/soniox"

      fixture = File.expand_path("spec/fixtures/soniox/openapi.json", __dir__)
      schema = JSON.parse(File.read(fixture))
      operations = schema.fetch("paths").flat_map do |path, methods|
        methods.keys.grep(/\A(?:get|post|put|patch|delete|head)\z/).map { |method| [method, path] }
      end
      errors = Soniox::Resources.binding_errors(operations)
      abort "Invalid Soniox Ruby bindings: #{errors.join(", ")}" if errors.any?

      puts "Pinned Soniox schema: #{operations.length} operations, all bound to executable resource methods"
    end
  end
end

task default: %i[spec rubocop rbs steep]
