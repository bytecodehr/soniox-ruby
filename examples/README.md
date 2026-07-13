# Examples

These programs are documentation, not part of the offline test suite. Most of
them contact Soniox when run and therefore require `SONIOX_API_KEY`; do not run
them during the B1 offline checkpoint.

- `plain_ruby.rb` — process-wide configuration and model discovery
- `rails_initializer.rb` — non-secret Rails initializer options
- `async_transcription.rb` — upload, wait, transcript, and cleanup
- `realtime_stt_twilio_mulaw.rb` — feed raw Twilio-compatible μ-law audio
- `rest_tts.rb` — synthesize directly to a file
- `realtime_tts.rb` — receive decoded realtime audio chunks
- `webhook_verification.rb` — verify before parsing a webhook
- `error_handling.rb` — typed, redacted failures

Run examples from the repository root with Bundler, for example:

```bash
SONIOX_API_KEY=... bundle exec ruby examples/plain_ruby.rb
```

Never put a key, customer recording, transcript, or generated customer content
in the repository.
