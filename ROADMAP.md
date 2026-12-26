# Roadmap

Each milestone should be reviewable independently. Update the status and handoff after each one.

## First release · Electricity import history

- [x] **01 · Repository** — initialise main, document boundaries and agree on a name.
- [ ] **02 · Swift foundation** — create a Swift 6 package. Test energy and power units, interval validation, tariff boundaries and both UK clock changes.
- [ ] **03 · Local storage** — open SQLite in Application Support. Test migrations on fresh and existing files, rollback, duplicate imports and corrected readings.
- [ ] **04 · Octopus REST** — fetch a bounded interval for one configured import meter. Test pagination, offsets, malformed data, authentication failures and throttling with synthetic responses.
- [ ] **05 · Backfill** — add Keychain setup and a date-range CLI import. Verify restarting an interrupted import leaves exactly one reading per interval.
- [ ] **06 · Offline query** — show daily and total kWh with observed and expected interval counts. Verify against fixture totals with networking disabled.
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

Milestone 01 complete. The agreed name is GridLess and the suggested GitHub slug is gridless. No remote or licence has been selected. Next up is 02. Create a GridLess package with a GridLessCore library, gridless executable and Swift Testing suite. Preserve the existing README and ignore rules. Run swift test and record the outcome here before moving to storage.
