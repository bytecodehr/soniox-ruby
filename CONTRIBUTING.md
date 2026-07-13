# Contributing

Thank you for helping improve this unofficial community SDK.

## Setup

```bash
bundle install
bundle exec rspec
bundle exec rubocop
bundle exec rbs -I sig validate
bundle exec steep check
bundle exec rake build
```

Tests must be deterministic and offline. WebMock blocks every network request;
use an injected HTTP transport or socket double instead of Soniox credentials.
Never add recordings, transcripts, API keys, Rails credential files, or other
customer data to fixtures.

## Pull requests

Keep changes focused, document public API behavior, and add regression tests.
Run the supported Rails appraisal when changing Railtie or generator behavior:

```bash
bundle exec appraisal rails_8_1 rspec spec/rails
```

By submitting a contribution, you agree that it is licensed under Apache-2.0.
Do not use Soniox trademarks or branding in a way that suggests this project is
official. Maintainers may revise repository and gem naming before publication.

## Releases

There is intentionally no working RubyGems release task or allowed production
push host. Do not publish the gem until Soniox approves the name or accepts
project ownership and the release checklist is updated.
