# frozen_string_literal: true

require_relative "soniox/version"
require_relative "soniox/configuration"
require_relative "soniox/errors"
require_relative "soniox/types"
require_relative "soniox/client"

module Soniox
  class << self
    def configuration
      @configuration ||= Configuration.new
    end

    def configure
      yield(configuration)
      reset_client!
      configuration
    end

    def client
      @client_mutex ||= Mutex.new
      pid = Process.pid
      return @client if @client && @client_pid == pid

      @client_mutex.synchronize do
        if !@client || @client_pid != pid
          @client = Client.new(configuration: configuration)
          @client_pid = pid
        end
        @client
      end
    end

    def reset_client!
      @client_mutex ||= Mutex.new
      @client_mutex.synchronize do
        @client&.close if @client_pid == Process.pid
        @client = nil
        @client_pid = nil
      end
      nil
    end

    def reset_configuration!
      reset_client!
      @configuration = Configuration.new
    end
  end
end

require_relative "soniox/railtie" if defined?(Rails::Railtie)
