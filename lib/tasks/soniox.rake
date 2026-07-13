# frozen_string_literal: true

namespace :soniox do
  desc "Inspect local Soniox configuration without making a network request"
  task :doctor do
    Rake::Task["environment"].invoke if Rake::Task.task_defined?("environment")
    require "soniox"
    require "soniox/rails"

    puts Soniox::Rails::Doctor.new.render
  end
end
