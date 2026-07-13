# frozen_string_literal: true

require "stringio"
require "pathname"

module Soniox
  module Resources
    module FileInput
      module_function

      def normalize(input, filename: nil)
        case input
        when Pathname
          io = input.open("rb")
          [io, filename || input.basename.to_s, true]
        when String
          if input.encoding == Encoding::BINARY
            io = StringIO.new(input)
            [io, filename || "upload.bin", true]
          else
            normalize(Pathname(input), filename: filename)
          end
        else
          raise ValidationError, "file must be a binary String, path, Pathname, or readable IO" unless input.respond_to?(:read)

          effective = filename || (input.respond_to?(:path) ? ::File.basename(input.path) : "upload.bin")
          [input, effective, false]

        end
      rescue Errno::ENOENT
        raise ValidationError, "file does not exist"
      end
    end
  end
end
