# GridLess

Understand when your home draws power from the grid, what it costs and how much you could save by shifting demand.

GridLess is a local-first home energy project for Apple Silicon Macs, written in Swift. The first release will import half-hourly electricity readings from Octopus Energy and let you explore them offline.

## Status

Planning stage. The repository contains the project design and [roadmap](ROADMAP.md). There is no runnable application yet.

## First release

The planned command-line workflow is to configure an import meter once, backfill a date range, then sync new readings whenever the Mac is available. Daily summaries will flag missing readings so an incomplete day never looks like an energy saving.

## Development

Start with the [architecture](docs/architecture.md) and the handoff in the roadmap. Use Swift 6 and Swift Package Manager. Keep each milestone independently testable.

## Privacy

Keep credentials in macOS Keychain and household records outside the checkout. Use synthetic test data only. Review staged files before publishing, including fixture contents. Integrations are read-only. No external AI service is required.
