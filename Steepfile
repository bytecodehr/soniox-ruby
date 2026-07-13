# frozen_string_literal: true

target :lib do
  signature "sig"
  # The prerelease publishes its public RBS contract first. Source-level
  # checking expands alongside per-resource signatures without blocking users
  # on untyped third-party HTTP/WebSocket internals.
  check "lib/soniox/version.rb"
end
