# Roadmap

Each milestone should be reviewable independently. Update the status and handoff after each one.

## First release · Electricity import history

- [x] **01 · Repository** — initialise main, document boundaries and agree on a name.
- [x] **02 · Swift foundation** — create a Swift 6 package. Test energy and power units, interval validation, tariff boundaries and both UK clock changes.
- [x] **03 · Local storage** — open SQLite in Application Support. Test migrations on fresh and existing files, rollback, duplicate imports and corrected readings.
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

Foundation split complete. GridLessCore has no provider dependency. The host registers Octopus
pull and Tesla poll types. The dispatcher attributes observations, coordinates historical
checkpoints, runs due polls and consumes cancellable watches. SQLite v2 preserves v1 identities
and adds origin and checkpoint storage. Tests cover rollback, migration and a synthetic feed.
CloudKitAdapter only maps records. Live sync still needs signing, account isolation and conflicts.

Next up is 04. Add malformed payload, authentication and rate-limit tests, then add Keychain onboarding,
persistent source UUIDs and a backfill command into the host. Test the Tesla load_power mapping
against an authorised site before relying on it. Implement credential renewal and check Fleet
costs before scheduling live polls. No live API or iCloud data is needed for make check.

The GitHub workflow builds on macOS and packages version tags. GridLess uses Apache 2.0.
