# frozen_string_literal: true

require "soniox"

audio_path = ARGV.fetch(0) { abort "usage: #{$PROGRAM_NAME} AUDIO_FILE" }
client = Soniox.client
transcription = nil

begin
  transcription = client.stt.transcribe(
    file: audio_path,
    model: "stt-async-v5",
    config: {language_hints: ["hr"]}
  )
  transcription = client.stt.wait(transcription.id, interval: 2, timeout: 120)
  abort "transcription failed: #{transcription.error_type}" unless transcription.status == "completed"

  puts client.stt.get_transcript(transcription.id).text
ensure
  if transcription
    client.stt.delete_if_exists(transcription.id)
    client.files.delete_if_exists(transcription.file_id) if transcription.file_id
  end
  client.close
end
