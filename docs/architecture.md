# GridLess architecture

For module boundaries and scheduling, follow the [plugin design](plugins.md). The package layout below describes the initial prototype.

Start with one Swift package, a small library and a thin executable. Use separate types and protocols for boundaries that need test doubles. Split targets as dependencies grow.

## Data flow

1. The CLI validates user input and obtains credentials from Keychain. Offline queries require no credentials.
2. A provider adapter uses Foundation and URLSession to fetch readings. Start with the [Octopus consumption endpoint](https://docs.oegb-kraken.energy/rest/guides/endpoints/). Use UTC bounds, follow pagination only on trusted origins and reject redirects that could disclose credentials.
3. A sync service requests bounded windows using structured concurrency. Commit readings and progress together per completed window. Retry transient failures with bounded backoff, respect Retry-After and stop on authentication errors. Track missing periods separately from progress so late readings can be recovered.
4. A SQLite store serialises writes and applies numbered migrations transactionally. Analytics reads local records through a query interface. The CLI, eventual SwiftUI app and on-device assistant share deterministic calculations.

## Storage choice

Use the system SQLite library initially. A single half-hourly channel produces about 17,520 rows in a normal year. Indexed range queries, small transactional writes and conflict updates suit this workload. DuckDB is attractive for large analytical scans and Parquet exploration. Revisit it if measured query costs justify another dependency. Keep SQL inside the store.

Keep the database under ~/Library/Application Support/GridLess/. Store only normalised readings initially. If replay becomes useful, retain allowlisted response fields locally with a retention limit. Never log credentials, meter identifiers, authenticated URLs or raw payloads.

## Measurement rules

- Identify a stream by source, meter and physical flow. Upsert intervals by stream and UTC start, validating duration. Record instantaneous power in watts separately from interval energy in watt-hours. Preserve provider precision.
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
