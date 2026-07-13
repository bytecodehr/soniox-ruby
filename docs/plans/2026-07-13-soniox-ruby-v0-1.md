# Soniox Ruby v0.1 offline implementation plan

Date: 2026-07-13
Status: completed — awaiting human checkpoint
Checkpoint: B1 only

## Outcome

Build a reusable `soniox-ruby` gem for plain Ruby and Rails. Version
`0.1.0.pre.1` covers the current Soniox REST and realtime API while remaining
fully offline in tests and diagnostics. The repository is local-only on
`main`, with no remote, commit, publish, or production credential access during
this bucket.

The later SayTrue target is:

```text
Twilio Media Streams -> Soniox STT -> Rails brain/tools
                     -> ElevenLabs Matilda -> Twilio
```

Soniox TTS remains a configurable alternative. Vapi remains an explicit option
for advanced deployments and is not changed here.

## Locked decisions

- Local repository: `/Users/marsh/ruby/soniox-ruby`
- Gem / require / namespace: `soniox-ruby` / `soniox` / `Soniox`
- One package supports Ruby and Rails; no separate `soniox-rails` gem.
- Ruby `>= 3.2`; optional Rails `>= 7.1`.
- Runtime dependencies: `httpx ~> 1.8`, `async-websocket ~> 0.30`.
- Apache-2.0, explicitly community-maintained and unofficial.
- RubyGems publishing remains disabled pending Soniox approval or ownership.
- Official Python SDK API vocabulary is pinned for attribution at commit
  `77a33ccb811ed8727068d6ef7e330a81505929fc`.
- No Soniox service call or real credential is used in B1.
- Existing SayTrue credentials, SayTrue code, and DPL code are untouched.

## Work breakdown

### 1. Bootstrap and governance

- Gem metadata, Ruby version, dependencies, build tasks, and ignore rules.
- README carries “Unofficial community SDK” prominently and uses no Soniox
  logo.
- Apache license, notice/attribution, changelog, contributing, security, and
  code of conduct.
- No functional release task; gem metadata points pushes at an invalid host.

### 2. Configuration, types, and errors

- `Soniox.configure`, `.configuration`, `.client`, `.reset_client!`, and an
  explicit `Soniox::Client`.
- Credential precedence: explicit client, global configuration, Rails
  credentials, environment.
- Global client recreated after a process fork; realtime sessions never shared.
- Immutable response/value objects retain unknown response keys in `extra`.
- Typed, redacted HTTP and realtime errors preserve safe diagnostic metadata.
- RBS signatures and a schema-drift task cover the public surface.

### 3. HTTP transport

- Injectable HTTPX transport for bearer JSON, multipart, and streaming.
- Configurable endpoints and timeouts, request ID propagation, pagination, and
  content-safe instrumentation.
- Automatic retries only for safe methods/pre-connect failures. Mutations and
  TTS generation are never replayed after sending begins. `429` retry requires
  explicit opt-in and respects bounded `Retry-After`.

### 4. Complete REST resources

- Files: upload, get, list/count/enumerate, and deletion workflows.
- STT: create/get/list/count/wait/transcript/delete plus file and URL
  transcription/translation convenience workflows.
- TTS: generate, stream, and write to file.
- STT/TTS models, voices/cloning, usage, concurrency, temporary API keys, and
  verified webhook payloads.
- Blocking/enumerator Ruby API; no duplicate async client abstraction.

### 5. Realtime STT and TTS

- `client.realtime.stt.connect` returns an `STTSession` with push/events,
  finalize, finish, pause/resume, keepalive, and bounded close.
- Croatian telephony-ready defaults: `stt-rt-v5`, μ-law, 8 kHz, mono.
- `client.realtime.tts.connect` returns a multiplexing connection with up to
  five `TTSStream` instances.
- TTS stream supports text writes, decoded audio events, finish, cancel,
  keepalive, and close; defaults are `tts-rt-v1`, PCM μ-law, 8 kHz.
- One reader, synchronized writers, thread-safe event queues, idempotent
  lifecycle, and injected fake sockets in tests.

### 6. Rails integration

- Railtie lazily discovers `credentials.dig(:soniox, :api_key)`, installs a
  Rails logger and parameter filters, and exposes safe notifications.
- Install generator writes a non-secret initializer only.
- `soniox:doctor` is offline and reports configuration source, endpoint hosts,
  versions, defaults, and local validation without any key-derived value.
- A dummy app verifies supported Rails versions and boot-without-network.

### 7. Verification, docs, and CI

- RSpec covers resources, transport, errors, pagination, streaming, lifecycle,
  concurrency, credential precedence, fork handling, filtering, and redaction.
- WebMock blocks every external request; fake sockets replace provider access.
- SimpleCov gates line and branch coverage at 90% for `lib/`.
- RuboCop, Steep/RBS, YARD, gem build, schema drift, secret scan, Ruby
  3.2/3.3/3.4/4.0, and Rails 7.1/7.2/8.0/8.1 matrices.
- Examples cover plain Ruby, Rails, asynchronous STT, realtime telephony STT,
  REST/realtime TTS, webhooks, and errors.

## Acceptance checklist

- [x] Repository has no remote, commits, or published package.
- [x] `require "soniox"` exposes `0.1.0.pre.1`.
- [x] Gem builds and installs into a temporary gem home.
- [x] Every current REST resource and realtime lifecycle has an offline test.
- [x] Rails dummy app resolves a fake encrypted credential.
- [x] `soniox:doctor` works offline and reveals no key-derived data.
- [x] Schema binding and pinned fixture agree.
- [x] Tests prove logs, errors, and instrumentation omit secrets and customer content.
- [x] RSpec, RuboCop, Steep, build, schema check, and Rails 8.1 appraisal pass.
- [x] SayTrue, DPL, and encrypted credential files remain unchanged.

## Verification commands

```bash
PATH="$(mise where ruby@4.0.1)/bin:$PATH" bundle install
PATH="$(mise where ruby@4.0.1)/bin:$PATH" bundle exec rspec
PATH="$(mise where ruby@4.0.1)/bin:$PATH" bundle exec rubocop
PATH="$(mise where ruby@4.0.1)/bin:$PATH" bundle exec steep check
PATH="$(mise where ruby@4.0.1)/bin:$PATH" bundle exec rake build
PATH="$(mise where ruby@4.0.1)/bin:$PATH" bundle exec rake soniox:schema:check
PATH="$(mise where ruby@4.0.1)/bin:$PATH" \
  bundle exec appraisal rails_8_1 rspec spec/rails
```

## Checkpoint and rollback

B1 ends after the offline verification report and human review. B2 may then use
the existing production Rails credential for a tightly bounded provider
contract test, but B1 never reads it.

Rollback is deletion of this new local repository. B1 has no database,
credential, SayTrue, DPL, Twilio, Vapi, or Soniox service side effect.
