# Roadmap

Each milestone should be reviewable independently. Update the status and handoff after each one.

## First release · Electricity import history

- [x] **01 · Repository** — initialise main, document boundaries and agree on a name.
- [x] **02 · Swift foundation** — create a Swift 6 package. Test energy and power units, interval validation, tariff boundaries and both UK clock changes.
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

02 complete. 03 and 04 underway. The test suite uses synthetic inputs. SQLite v1 handles reading corrections and migrations from version zero. Tariffs are modelled only. CLI init and backup work with a local database. The daily LaunchAgent is an uninstalled template. No live credentials, upload or remote configured.

Next, review the [canonical domain and plugin design](docs/plugins.md) before continuing 03 and 04. Agree on stream identity and migration rules, then separate Domain, PluginAPI, dispatcher, adapters and host registration. Prove independence with a synthetic plugin. Resume rollback, schema rejection, checkpoint and Keychain work after that review.

Private CloudKit sync is deferred until paid Apple Developer enrolment. Reading.record and the pending flag are preparatory only. Add change tokens, revision-safe acknowledgement, conflict handling, remote import and account isolation before enabling sync.

Engineering standards added in AGENTS.md and CONTRIBUTING.md. The provider tests now require a
distinct second page and check request routing separately. The module split remains planned.
