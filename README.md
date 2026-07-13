# soniox-ruby

[![CI](https://github.com/bytecodehr/soniox-ruby/actions/workflows/ci.yml/badge.svg)](https://github.com/bytecodehr/soniox-ruby/actions/workflows/ci.yml)

**Unofficial community Ruby and Rails SDK** for the Soniox REST and realtime
speech-to-text and text-to-speech APIs. It works in plain Ruby and includes an
optional Rails integration in the same gem. This project is not sponsored,
endorsed, or maintained by Soniox.

The SDK is currently a prerelease. Do not publish it to RubyGems or present it
as an official Soniox package until Soniox approves the name or accepts project
ownership.

## What it covers

- Files and asynchronous speech-to-text workflows
- REST and streaming text-to-speech
- STT and TTS model discovery
- Voice listing and cloning lifecycle
- Usage logs and concurrency limits
- Temporary API keys
- Webhook parsing and constant-time signature verification
- Realtime STT and multiplexed realtime TTS
- Rails encrypted credentials, filtered logging, instrumentation, generator,
  and offline diagnostics

The resource layout intentionally follows the official Python SDK:

```ruby
client.files
client.stt
client.tts
client.models
client.tts_models
client.voices
client.usage_logs
client.concurrency_limits
client.auth
client.webhooks
client.realtime
```

See the [official Soniox documentation](https://soniox.com/docs) for service
behavior, supported models, formats, limits, and billing.

## Requirements

- Ruby 3.3 or newer
- Rails 7.1 or newer when using the Rails integration

## Installation

Until project ownership and publishing are settled, pin the public Git
repository to a reviewed commit:

```ruby
gem "soniox-ruby",
    git: "https://github.com/bytecodehr/soniox-ruby.git",
    ref: "REVIEWED_COMMIT_SHA",
    require: "soniox"
```

For local SDK development, use a path instead:

```ruby
gem "soniox-ruby", path: "../soniox-ruby", require: "soniox"
```

Then run `bundle install` and load the client:

```ruby
require "soniox"
```

## Configuration

Plain Ruby applications can configure a process-wide client:

```ruby
Soniox.configure do |config|
  config.api_key = ENV.fetch("SONIOX_API_KEY")
  config.connect_timeout = 5
  config.read_timeout = 30
end

client = Soniox.client
```

An explicit client key always wins over global configuration:

```ruby
client = Soniox::Client.new(api_key: temporary_key)
```

Credential resolution order is:

1. `Soniox::Client.new(api_key:)`
2. `Soniox.configure { |config| config.api_key = ... }`
3. `Rails.application.credentials.dig(:soniox, :api_key)`
4. `SONIOX_API_KEY`

`Client#credential_source` exposes only the source label (`explicit`, `config`,
`rails_credentials`, or `env`), never any key-derived value. The offline
doctor uses the same labels and reports `missing` when no credential exists.

The global REST client is memoized per process ID and recreated after a Puma
fork. Realtime sessions are never global singletons.

### Rails

Store the key in encrypted credentials:

```yaml
soniox:
  api_key: your-key-here
```

The Railtie discovers it lazily; it does not connect during application boot.
The install generator creates an initializer with non-secret options only:

```bash
bin/rails generate soniox:install
bin/rails soniox:doctor
```

`soniox:doctor` is offline. It reports whether a credential is available and
where it came from, but never prints its value, fingerprint, prefix, suffix, or
length.

Requests emit `request.soniox` and realtime operations emit
`realtime.soniox`. Instrumentation includes operation, duration, status, model,
and byte counts when relevant. It never includes authorization, webhook
secrets, audio, transcript text, or synthesis text.

## REST examples

Resources expose blocking methods and enumerators. The HTTP transport is safe
to use across threads and fibers; each returned stream must be consumed or
closed by its owner.

```ruby
models = client.models.list
limits = client.concurrency_limits.get

client.usage_logs.each(start_time: Time.now.utc - 86_400, end_time: Time.now.utc) do |entry|
  puts entry.id
end
```

See [`examples/`](examples/) for file upload, asynchronous transcription, REST
TTS, webhook verification, and error handling.

## Realtime Croatian telephony STT

Soniox accepts Twilio's 8 kHz μ-law payload without transcoding. The realtime
STT defaults are `stt-rt-v5`, `mulaw`, 8 kHz, mono, with endpoint detection:

```ruby
session = client.realtime.stt.connect(language_hints: [ "hr" ])

begin
  twilio_audio_chunks.each { |bytes| session.push(bytes) }
  session.finish

  session.each_event do |event|
    case event.type
    when :result
      final_text = event.tokens.filter_map do |token|
        token[:text] if token[:is_final] && token[:text] != "<end>"
      end.join
      puts final_text unless final_text.empty?
    when :endpoint
      handle_end_of_turn(event.tokens)
    when :error
      raise event.error
    end
  end
ensure
  session.close
end
```

Use `pause`, `resume`, `finalize`, and `keep_alive` only while the session is
open. `finish` and `close` are idempotent and bounded.

## Realtime TTS

A TTS connection can multiplex up to five streams. The defaults are
`tts-rt-v1`, `pcm_mulaw`, and 8 kHz:

```ruby
connection = client.realtime.tts.connect
stream = connection.stream(language: "hr", voice: "YOUR_VOICE_ID")

begin
  stream.write("Dobar dan. Kako vam mogu pomoći?")
  stream.finish
  stream.each_audio { |mulaw_bytes| twilio_socket.send(mulaw_bytes) }
ensure
  stream.close
  connection.close
end
```

Call `cancel` during barge-in. Audio yielded after cancellation must be ignored
by the application generation that initiated the stream.

## Errors and retries

All SDK failures inherit from `Soniox::Error`. Useful subclasses include
`ValidationError`, `AuthenticationError`, `InvalidRequestError`,
`NotFoundError`, `ConflictError`, `RateLimitError`, `ServerError`,
`ConnectionError`, `RealtimeError`, `StateError`, and
`InvalidWebhookSignatureError`.

Errors preserve status, Soniox error type, request ID, and validation details,
while redacting sensitive payload fields. Safe GET/HEAD requests automatically
retry only pre-connect failures. Mutating requests and TTS generation are not
replayed after sending starts. A `429` delay is honored only when the caller
explicitly enables the retry policy.

```ruby
begin
  client.models.list
rescue Soniox::RateLimitError => error
  warn "Soniox throttled request #{error.request_id}"
end
```

## Development

```bash
bundle install
bundle exec rspec
bundle exec rubocop
bundle exec rbs -I sig validate
bundle exec steep check
bundle exec rake build
bundle exec rake soniox:schema:check
bundle exec appraisal rails_8_1 rspec spec/rails
```

The test suite blocks all network access. It uses injected transports and
socket doubles and must never require a real Soniox key.

## Reporting issues

Report bugs and feature requests on the
[GitHub issue tracker](https://github.com/bytecodehr/soniox-ruby/issues).
Never report a vulnerability or an exposed credential in a public issue;
follow [SECURITY.md](SECURITY.md) instead.

## License and naming

Licensed under Apache-2.0. See [`NOTICE`](NOTICE) for attribution. Soniox names
and trademarks are used only to describe API compatibility; no Soniox logo or
branding assets are included.
