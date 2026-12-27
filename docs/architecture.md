# GridLess architecture

See the [module graph and plugin lifecycle](plugins.md). GridLessCore holds canonical values.
Only the host catalog knows concrete integrations. SQLite and CloudKit adapters live in separate targets.

## Follow a single site reading

Start with [the dashboard integration test](../Tests/DashboardTests/DashboardTests.swift).
Search for `sitePollReplaysWithoutChangingMeterTotals`. It runs the same synthetic
snapshot twice and checks what the app sees after reopening SQLite.

1. [HomeFeeds](../Sources/GridLessApp/HomeFeeds.swift) turns **Read site** into
   the same named command the CLI uses. [TeslaCommands](../Sources/TeslaCommands/TeslaCommands.swift)
   selects a configured source and gives the plugin a closure to fetch its token.
2. [ManualRequest](../Sources/Dispatcher/ManualRequest.swift) reserves the attempt
   before a remote call. [Dispatcher.pollOnce](../Sources/Dispatcher/Dispatcher.swift)
   resolves the registered plugin and calls its `poll` implementation. The actor
   tracks active sources across suspension points.
3. [Tesla.poll](../Sources/TeslaPlugin/Tesla.swift) maps one response to a set
   of [observations](../Sources/GridLessCore/Reading.swift). Battery watts and state
   of charge share a device and channel, but their distinct metrics produce distinct
   streams. The dispatcher attaches provenance before committing the batch.
4. [Store.commit](../Sources/GridLessStorage/Store.swift) opens a transaction.
   [Journal.record](../Sources/GridLessStorage/Journal.swift) skips unchanged facts
   and links corrections. Follow `project` in the same file to see replay.
5. [DashboardData](../Sources/GridLessApp/DashboardData.swift) separates verified
   half-hour meter totals from instantaneous site readings. [SiteCard](../Sources/GridLessApp/SiteCard.swift)
   presents the last reading per channel. [SiteDay](../Sources/GridLessApp/SiteDay.swift)
   handles daily site energy separately, so refreshing a snapshot cannot change a bill.

For a Rust reader, begin with protocols and their conformances as you would
traits and their implementations. Swift actors isolate mutable state, but an
`await` lets another task enter the actor. That is why reservations which must
survive a second process also need a database transaction.

## Target data flow

1. The CLI validates user input and obtains credentials from Keychain. Offline queries require no credentials.
2. A provider adapter uses Foundation and URLSession to fetch readings. Start with the [Octopus consumption endpoint](https://docs.oegb-kraken.energy/rest/guides/endpoints/). Use UTC bounds, follow pagination only on trusted origins and reject redirects that could disclose credentials.
3. A sync service requests bounded windows using structured concurrency. Commit readings and progress together per completed window. Retry transient failures with bounded backoff, respect Retry-After and stop on authentication errors. Track missing periods separately from progress so late readings can be recovered.
4. A SQLite store serialises writes and applies numbered migrations transactionally. Analytics reads local records through a query interface. The CLI and SwiftUI app share the same ledger. Future analysis plugins should reuse deterministic calculations.

## Storage choice

Use the system SQLite library initially. A single half-hourly channel produces about 17,520 rows in a normal year. Indexed range queries, small transactional writes and append-only events suit this workload. DuckDB is attractive for large analytical scans and Parquet exploration. Revisit it if measured query costs justify another dependency. Keep SQL inside the store.

Keep the database under ~/Library/Application Support/GridLess/. Store canonical [events](events.md) and operational cursors. Exclude raw provider responses. Never log credentials, meter identifiers, authenticated URLs or raw payloads.

## Measurement rules

- Identify a stream by source, meter and physical flow. Append linked corrections by stream and UTC start, validating duration. Record instantaneous power in watts separately from interval energy in watt-hours. Preserve provider precision.
- Use half-open intervals. Convert Europe/London day boundaries to UTC independently. Expect 46, 48 or 50 half-hours. Missing readings remain unknown.
- Model effective tariff periods with currency, unit rates and standing charges separately. Preserve rate provenance and dispatch overrides. A fixed overnight window alone cannot establish actual smart charging savings.
- Keep grid imports, exports, battery flows, household loads and EV charging separate. A charger and a vehicle may describe the same energy. Track device installation and removal dates.
- Require measured heat output and electrical input for heat pump performance. Verify Cosy access before promising history. Assess Tesla request costs and avoid wake-ups. Never send device commands.

## Testing

Inject the clock, transport and store where needed. Use synthetic fixtures and disposable databases. Run swift test without credentials or live services. Keep any live smoke test separate and opt-in.

## Integration decisions

Use direct Swift clients. [Home Assistant Tesla Fleet](https://www.home-assistant.io/integrations/tesla_fleet/) and the [community UK Octopus adapter](https://github.com/BottlecapDave/HomeAssistant-OctopusEnergy) are alternatives for an existing Home Assistant installation. They introduce a separate runtime and still depend on upstream access.

Check [Octopus authentication](https://docs.oegb-kraken.energy/rest/guides/api-basics/), [Tesla energy endpoints](https://developer.tesla.com/docs/fleet-api/endpoints/energy) and [billing](https://developer.tesla.com/docs/fleet-api/billing-and-limits) before live tests.

Use indexed chronological SQLite queries to produce training windows. Keep feature generation in Swift and benchmark analytical scans before adding a second engine. Keep iCloud Drive snapshots independent from eventual [private CloudKit sync](https://developer.apple.com/documentation/cloudkit/cksyncengine-4b4w9).
