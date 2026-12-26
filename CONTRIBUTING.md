# Contributing to GridLess

Use a Mac with Xcode, Swift 6 and xcrun swift-format. Run commands from the repository root.

1. Read [AGENTS.md](AGENTS.md) for project boundaries and the [Swift standards](docs/coding-standards.md).
2. Pick one behaviour from [the roadmap](ROADMAP.md). For integrations, read the
   [plugin guide](docs/plugins.md) and document supported capabilities, units, permissions and costs.
3. Write a focused test that exposes the missing behaviour. Run `make test`, implement the change
   and confirm the test passes. Use synthetic data only.
4. Run `make format` to apply formatting and inspect the diff. Run `make check` for strict lint,
   a test build with Swift warnings treated as errors, tests and Git whitespace checks.
5. Update relevant docs and submit a small pull request describing the behaviour and evidence.
   Explain any schema changes, compatibility impact and recovery steps.

The checks run locally without a paid developer account. Never attach real responses, database
copies, tokens or household information to issues or pull requests.

## Licence

Contributions are accepted under the [Apache License, Version 2.0](LICENSE).
Include any required attribution for third-party code.
