# Soniox OpenAPI fixture

`openapi.json` is pinned from the Apache-2.0 licensed Soniox Python SDK:

- Repository: https://github.com/soniox/soniox-python
- Commit: `77a33ccb811ed8727068d6ef7e330a81505929fc`
- Source path: `tests/data/openapi.json`
- Retrieved: 2026-07-13

The fixture is used only by offline contract and schema-drift tests. Runtime code
does not load it and the test suite never contacts Soniox.
