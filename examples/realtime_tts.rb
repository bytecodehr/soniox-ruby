# frozen_string_literal: true

require "soniox"
require "fileutils"

voice = ARGV.fetch(0) { abort "usage: #{$PROGRAM_NAME} VOICE [OUTPUT]" }
output = ARGV.fetch(1, "tmp/realtime-pozdrav.mulaw")
FileUtils.mkdir_p(File.dirname(output))

client = Soniox.client
connection = client.realtime.tts.connect
stream = connection.stream(language: "hr", voice: voice)

begin
  stream.write("Dobar dan. ")
  stream.finish("Kako vam mogu pomoći?")
  File.open(output, "wb") { |audio| stream.each_audio { |chunk| audio.write(chunk) } }
ensure
  stream.close unless stream.terminated?
  connection.close
  client.close
end
