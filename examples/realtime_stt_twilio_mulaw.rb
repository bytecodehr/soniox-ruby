# frozen_string_literal: true

require "soniox"

audio_path = ARGV.fetch(0) { abort "usage: #{$PROGRAM_NAME} AUDIO_MULAW_FILE" }
client = Soniox.client
session = client.realtime.stt.connect(language_hints: ["hr"])

reader = Thread.new do
  session.each_event do |event|
    raise event.error if event.error?

    text = event.tokens.filter_map do |token|
      token[:text] if token[:is_final] && token[:text] != "<end>"
    end.join
    puts text unless text.empty?
  end
end

begin
  File.open(audio_path, "rb") do |audio|
    session.push(audio.read(160)) until audio.eof? # 20 ms at 8 kHz μ-law
  end
  session.finish
  reader.join
ensure
  session.close
  client.close
end
