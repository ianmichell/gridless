# Roadmap

Each milestone should be reviewable independently. Update the status and handoff after each one.

## First release · Electricity import history

- [x] **01 · Repository** — initialise main, document boundaries and agree on a name.
- [x] **02 · Swift foundation** — create a Swift 6 package. Test energy and power units, interval validation, tariff boundaries and both UK clock changes.
- [x] **03 · Local storage** — open SQLite in Application Support. Test migrations on fresh and existing files, rollback, duplicate imports and corrected readings.
- [x] **04 · Octopus REST** — fetch a bounded interval for one configured import meter. Test pagination, offsets, malformed data, authentication failures and throttling with synthetic responses.
- [x] **05 · Bounded backfill** — Keychain setup, named directional meters and one-page backfill for the sample week.
- [x] **06 · Offline query** — half-hour inspection, seven UK days of observed totals, expected interval counts and a terminal chart.
- [ ] **07 · Incremental sync** — resume from durable progress, revisit recent readings and repair gaps. Test late corrections and simulated sleep. Smoke-test locally with an authorised account before tagging v0.1.

## After v0.1

1. Add launchd scheduling, collection health, meter changes and manual household events.
2. Import tariff history and reconcile peak, off-peak and smart dispatch costs against bills.
3. Add weather and read-only device data one integration at a time. Verify availability, scopes and costs before implementation.
4. Build baseload, change detection, heating performance, battery savings and solar scenarios. Document assumptions and uncertainty for each.
5. Add SwiftUI and Charts on top of the same queries.
6. Compare local forecasts against simple baselines using chronological holdouts. Version datasets, feature definitions and models locally.
7. Expose validated read-only queries through Foundation Models with explicit handling for unavailable data.

## Handoff

SQLite v3 uses [immutable events](docs/events.md). The [Octopus commands](docs/octopus.md)
support named import and export meters, weekly backfill, terminal reports, verification of
agreement history and published unit prices. Unknown historical sources remain isolated.
The initial import sample was live-tested. Export, account lookup and price requests have
synthetic tests. No Tesla calls or scheduled sync.

Next, plan incremental collection with explicit control over request frequency. Keep the
week limit until agreed otherwise. Consider meter changes and historical direction corrections
before automatic account discovery. Published rates exclude smart dispatch and billing adjustments.
The backup command captures SQLite only, excluding local setup and Keychain.
