# Security policy

## Reporting a vulnerability

Do not open a public issue for a vulnerability or exposed credential. Until a
private security contact is configured for the eventual repository, report the
issue privately to the repository owner. For vulnerabilities in the Soniox API
or service, use Soniox's official security channel.

Include the affected version, reproduction steps, impact, and any suggested
mitigation. Do not include live API keys, customer audio, transcripts, or other
personal data.

## Supported versions

This project is prerelease software. Only the latest prerelease receives
security fixes.

## Secret handling

- Prefer Rails encrypted credentials or a process environment variable.
- Never pass secrets on a command line or print key fingerprints.
- HTTP authorization, webhook secrets, audio, transcripts, and synthesis text
  are redacted from errors, logs, and instrumentation.
- Revoke a key immediately if it may have been disclosed.
