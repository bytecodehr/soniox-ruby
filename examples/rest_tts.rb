# frozen_string_literal: true

require "soniox"
require "fileutils"

voice = ARGV.fetch(0) { abort "usage: #{$PROGRAM_NAME} VOICE [OUTPUT]" }
output = ARGV.fetch(1, "tmp/pozdrav.mulaw")
FileUtils.mkdir_p(File.dirname(output))

client = Soniox.client
bytes = begin
  client.tts.generate_to_file(
    output,
    text: "Dobar dan. Kako vam mogu pomoći?",
    voice: voice,
    model: "tts-rt-v1",
    language: "hr",
    audio_format: "pcm_mulaw",
    sample_rate: 8_000
  )
ensure
  client.close
end

puts "wrote #{bytes} bytes to #{output}"
