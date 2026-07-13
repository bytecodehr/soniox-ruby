# Changelog

All notable changes are documented here. The project follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and intends to use
[Semantic Versioning](https://semver.org/spec/v2.0.0.html) after the first
stable release.

## [Unreleased]

### Changed

- Raised the minimum supported Ruby version from 3.2 to 3.3. Ruby 3.2 is
  end-of-life, and the current async WebSocket dependency stack
  (async-websocket 0.30.1 with its async, console, protocol-http, and
  io-event dependencies) requires Ruby 3.3 or newer.
- Pointed the gem homepage and documentation metadata at the GitHub
  repository and added source code, changelog, and bug tracker URLs to the
  gem metadata.

### Fixed

- Force HTTP/1.1 negotiation and keep the Async reactor alive for Soniox
  realtime WebSocket sessions.
- Declared `logger` and `base64` as runtime dependencies. They are no longer
  default gems on modern Rubies, so `require "soniox"` and realtime TTS audio
  decoding could raise `LoadError` in isolated gem installations.
- CI now installs the built gem package together with its runtime
  dependencies into an isolated gem home and requires it from outside the
  source tree, so packaging mistakes fail the build.
- Replaced the gitleaks GitHub Action, which requires a paid license for
  organization-owned repositories, with a checksum-pinned gitleaks CLI scan
  of the full git history.

### Added

- Initial community Ruby SDK for Soniox REST and realtime APIs.
- Optional Rails credentials, logging, filtering, instrumentation, generator,
  and offline diagnostics integration.
- RBS signatures, tests, CI matrices, and executable examples.

## [0.1.0.pre.1] - 2026-07-13

- Initial prerelease scaffold.
