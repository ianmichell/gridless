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

## Storage maintenance backlog

- [ ] Measure journal, index, WAL and backup growth against several years of half-hour
  readings and higher-frequency devices. Set a disk budget and maintenance thresholds.
- [ ] Design immutable archive segments and verified snapshots. Preserve source IDs,
  correction links, reversals, pending sync and replay across archive boundaries.
  Test interrupted compaction, restoring a backup and reimporting an archived interval.
  Agree retention and recovery rules before removing any local history.
- [ ] Evaluate SQLite checkpoint and VACUUM scheduling separately. Measure reclaimed
  space, temporary disk requirements and downtime on a copy first.

## Handoff

SQLite v3 uses [immutable events](docs/events.md). The [Octopus commands](docs/octopus.md)
support named import and export meters, weekly backfill, terminal reports, verification of
agreement history and published unit prices. Unknown historical sources remain isolated.
Import and GraphQL agreement discovery were live-tested. The standard rate series was empty. All four published EV tariff bands were fetched and cached. Mapping bands to billed intervals remains open.  Site collection is separately opt-in.

Next, plan incremental collection with explicit control over request frequency. Keep the
week limit until agreed otherwise. Consider meter changes and historical direction corrections
before automatic account discovery. Published rates exclude smart dispatch and billing adjustments.
The backup command captures SQLite only, excluding local setup and Keychain.

Weekly history can now step backwards with backfill --previous. One additional historical
week was imported and verified offline. The original sample and chart remain anchored.
Tariff discovery exchanges the API key for a temporary GraphQL session. Cosy status is an
opt-in live probe. See docs/octopus-capabilities.md before adding historical heating events.
The mixed-household replay fixture covers overlapping grid feeds, zone temperatures,
a charger and paired thermal/electrical measurements.

Built-in command adapters and local executable plugins share the command registry.
Runtime plugins can sample and analyse a UTC day. Next, design a GitHub index with
publisher identity, integrity verification, compatibility checks and explicit installation.
No remote installation or sandbox is implemented yet.

Bounded history runs up to four weekly pages. Export pairing, export sampling, published export prices and heating status were live-tested.
Campaign participation and offline session records have fixture tests.
Complete the [physical checks](docs/octopus.md#physical-checks) before bulk history.
No automatic reward estimates or equipment commands.

## Price reconciliation

- [x] Preserve published VAT-exclusive and VAT-inclusive unit rates by effective interval.
  Older gross-only snapshots retain unknown VAT. Equal amounts alone do not establish tax status.
- [ ] Import dated daily standing charges and explicit tax treatment from supplier evidence.
  Separate export credits, EV dispatch adjustments, promotional credits and billed VAT.
- [ ] Verify supplier rounding and aggregation against a statement spanning a price change.
  Keep original meter precision and reconcile energy, net charges, VAT and total independently.
  See [Octopus REST billing notes](https://docs.oegb-kraken.energy/rest/guides/endpoints/).

## Household sharing backlog

- [ ] Prototype [CloudKit sharing](https://developer.apple.com/documentation/cloudkit/sharing-cloudkit-data-with-other-icloud-users)
  with a private CKShare invitation to another Apple Account. Default to read-only access
  to selected household readings, tariff history and cost summaries. Keep provider credentials,
  meter identifiers and device configuration private. One collector owns ingestion.
- [ ] Verify invitation acceptance, offline catch-up, revocation and local cache handling
  with two separate accounts. Keep iCloud Drive backups independent of live sharing.

The offline monthly projection reports per-meter coverage using local civil months.
Dated history batches can continue before an inspected gap without generating
replacement values. Dated export weeks preserve partial coverage while moving back.

## Smart home dashboard

- Implemented a native macOS overview, menu bar, configurable cards, UK weather,
  manual and scheduled sensor reads, device channels and period-based history.
- Added a collapsible sidebar, independent grid and heating selection and hourly
  grid cost estimates using published tariff bands at the sample time.
- Next, render device capabilities without
  requiring a verified electricity history. Keep physical controls disabled.
- Added a continuous site import total and estimated energy cost for today.
  Optional intraday reads replace scheduled snapshots under the same budget.
- Insights compares three local daily models in a rolling historical replay.
  The dashboard now estimates remaining home use and grid import by midnight.
  Next, capture predictions prospectively and compare them with later observations.
  Defer conversational access and automation.

## Energy site telemetry

- Implemented manual site snapshots through the dispatcher and a dashboard card
  for home, solar, grid, battery power and charge level. Tested with fixtures.
- Added five-minute site energy imports, a seven-day gap scan and weekly
  comparisons for the selected site and flow. Each manual import fetches at most one day.
- Added a timestamp-aligned overview flow and resumable four-day history batches
  at 30-second intervals independent of the live cadence. Snapshot power is never extrapolated into energy.
- Validate timestamps and flow directions against the Tesla app before relying
  on household results. Opt-in site collection includes a daily history check.
- Later, add a collapsible icon sidebar, discuss near-real-time cadence, and
  evaluate unusual usage notifications against a local household baseline.

## Tesla onboarding

- EU CLI setup now uses the default browser, energy-only OAuth, site discovery and
  Keychain session rotation. Initial household consent and a site snapshot were verified.
- Move connection and site selection to native settings. For distribution, keep
  developer secrets outside the client and separate partner registration from user login.
  Explore a hosted OAuth exchange so households need no developer account. Review
  scope, token custody, shared billing and revocation before enabling this.

## Site history and request limits

- One completed UK day per manual history request. Compare site import against
  complete meter days and retain source-specific Wh without estimated gap filling.
- A local UTC monthly allowance and the existing per-source cooldown cover both
  app and CLI site reads. Keep the cloud feed for historical imports.
- Later, evaluate independent read-only LAN plugins for the
  [Powerwall or Backup Gateway](https://www.home-assistant.io/integrations/powerwall/)
  and [Wi-Fi Gen 3 Wall Connector](https://www.home-assistant.io/integrations/tesla_wall_connector/).
  Confirm model, firmware and exposed measurements first, especially on Powerwall 3.
  Trial dispatcher-managed 10-second samples locally. Keep connection status
  separate from charging power, credentials in Keychain and local provenance
  distinct from Fleet API history. Never infer a disconnect from zero watts.
- Validate history across seasons before considering bounded multi-day batches.

## Meter freshness and heat pump performance

- The app and CLI can update missing intervals from the last seven completed UK days.
  Explicit end dates can move past the original sample without changing it.
- The Heating view supports matched electrical input and delivered heat from a
  canonical pump feed. Identify a supported Cosy measurement source before enabling
  live COP. Validate delivered heat and input against supplier totals, including
  the treatment of domestic hot water and auxiliary heaters.

## Power and weather

- Record timestamped current weather estimates and compare preceding outdoor
  and reported zone temperatures with observed home or dedicated pump power.
- For predictions, preserve historical forecast issue times separately from valid
  times. Evaluate the indoor–outdoor temperature gap, recent temperature trend,
  water heating and occupancy schedules against a time-of-week baseline. Avoid
  using future observations as forecast inputs. Add local weather station support.

See the [insight model catalogue](docs/insight-models.md) for candidate baselines,
evaluation criteria and data requirements. Require complete, consistent coverage for each model. Prioritise consumption trends over automation.

## Vehicle presence and charging

- The site equipment command reports available battery, gateway and charger model
  names and the installation date. It does not discover local IP addresses.
- Later, record an explicit plug connection event separately from charging power.
  Show a car and cable on the overview while connected, including when scheduled,
  paused or full. Only animate power while it is flowing. Distinguish unknown and
  stale connection states. Do not infer vehicle identity from a charger reading.
- Keep any future vehicle telemetry separately authorised and read-only. Do not
  wake parked vehicles. Use synthetic fixtures for connected idle, charging,
  disconnected and stale data.

### Local telemetry progress

- Implemented optional transient Powerwall aggregate and Gen 3 connector readers,
  dispatcher pacing, expiry and a plug-driven car graphic. Offline fixtures cover
  parsing and sign conventions. Authenticated hardware validation remains open.
- Next, compare local snapshots against the vendor app and check recovery after
  sleep before enabling any persistent aggregation or predictive features.

- Native local feeds now declare their preferences through PluginAPI. The macOS
  Settings scene renders them independently. Fleet and Octopus onboarding still
  use the CLI. External executable preference support remains future work.

## Backend portability discussion

- [ ] Map the boundaries between plugin execution, scheduling, storage and Apple
  clients before choosing a hosted or cross-platform backend. Decide how iCloud
  backup and sharing fit alongside a service running on another OS. Keep local
  storage and existing backups unchanged pending that discussion.
