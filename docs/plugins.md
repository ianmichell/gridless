# Provider plugins and the canonical model

GridLess combines built-in SwiftPM adapters with installed executables. Use `swift run gridless plugins` to inspect
the host catalog without starting a network request. A plugin implements one or more protocols
from PluginAPI. Only the composition root selects both built-in adapters.

## Dependencies

Arrows mean imports. The host is the composition root.

```text
Host → Dispatcher → PluginAPI → GridLessCore
Host → CommandAPI → Dispatcher + GridLessStorage
Host → OctopusCommands → OctopusPlugin → PluginAPI
Host → TeslaCommands → TeslaPlugin → PluginAPI
Host → GridLessStorage → Dispatcher (Ingestion) + GridLessCore
CloudKitAdapter → GridLessCore
```

GridLessCore imports no GridLess module. PluginAPI defines capabilities and request/result types.
The dispatcher receives registered instances and an ingestion interface from the host. Neither
the dispatcher nor a plugin imports a concrete peer. Analytics consumes canonical observations.
A new feed for existing quantities needs a plugin, tests and host registration only.

## Command routing

The host owns init, backup, help and discovery. A CommandPlugin advertises commands
and supported sample targets. The registry validates `gridless <plugin> sample <target>`
and passes a typed target to the adapter. Use `context.invoke` for delegation.
Repeated invocations on the active call stack and depth beyond 16 are rejected.
Transport plugins do not import their peers. A future TUI can reuse this registry.
Current command output is terminal-oriented.

## Local executable plugins

Install only trusted code. A child process runs with your user permissions, including
potential network and file access. There is no sandbox or automatic download.
Put a directory named `example.gridless` in
`~/Library/Application Support/GridLess/Plugins/` with an executable `run`
and this `plugin.json` manifest. Either targets or analysis can be omitted.

```json
{"version":1,"name":"example","targets":["import","export"],"analysis":["forecast"]}
```

Discovery reads metadata at startup. Names must be unique. Remove the directory to
uninstall. Keep source identity files outside the bundle intact when upgrading.

- `gridless example sample import` invokes `run sample import`. Return a JSON array of
  1–512 canonical Observation values on stdout. The dispatcher validates provenance
  and commits the batch. Export requires outbound observations, import and load inbound.
- `gridless example forecast 2026-01-01` invokes `run forecast 2026-01-01`. The host
  supplies a JSON array of canonical Reading values across **all sources** starting
  on that UTC day via stdin. Use a local model. Return one JSON string on stdout.
  Analysis does not write derived results to the ledger.
- Exit zero on success. Output must fit within 1 MiB. The host provides no credentials.
  Only PATH is supplied in the environment. See Tests/CommandTests/RoutingTests.swift
  for a runnable fixture. The GitHub distribution index is planned separately.

## Identity and provenance

A plugin declares a stable discriminator such as org.example.meter. Use namespaced strings wrapped
in a value type. Reject duplicate registrations. Discriminators are opaque outside registration
and source selection. Never derive them from a display name, account number or Swift type name.

The host assigns each configured connection a persistent source UUID. Two installations can run
the same plugin. The dispatcher attaches the registered discriminator and source UUID to output.
Each stream has a stable identity for a measurement boundary, quantity, direction and sampling
semantics. A reading retains provenance, stream, UTC time, quality and any interval duration.
Identical imports are no-ops. Corrections append linked events under the same sample identity.

Site, device and source are distinct. A battery, electricity meter, EV charger or heat pump has
a vendor-independent type. A device can have several sources. Import measured at the grid meter
and import reported by the battery gateway can describe one flow. Preserve both, choose one
authoritative stream for a total and expose disagreement. Never deduplicate by timestamp alone.

## Collection lifecycle

| Capability | Dispatcher owns | Plugin owns |
| --- | --- | --- |
| Pull | Request historical windows and resume checkpoints | Fetch bounded pages and translate results |
| Poll | Decide cadence, rate budget and missed runs | Perform one current-state read |
| Watch | Start, cancel and reconnect a subscription | Yield observations and close transport on cancellation |

Plugins advertise only supported capabilities. A watch may maintain a connection while subscribed.
It must release resources when cancelled. Plugins report throttling hints, transient failures and
authentication errors to the dispatcher. They never sleep between scheduled jobs. Isolate failures
per source so one unavailable feed cannot stall others. Commit readings and the next checkpoint
atomically before advancing. Bound concurrent work and reconcile gaps after sleep.

## Measurements

Use standard physical definitions and case-sensitive unit symbols. Convert at the adapter boundary
and use typed quantities internally. Keep display preferences separate from stored values.

| Quantity | Canonical representation |
| --- | --- |
| Active power | W |
| Electrical or thermal energy | Wh, with the energy domain explicit |
| Voltage, electric current, frequency | V, A, Hz |
| Temperature | °C |
| State of charge, relative humidity | %, with distinct quantity types |
| Irradiance | W/m² |
| Unit price | Decimal amount with explicit currency per kWh |

Use UTC instants and half-open intervals. Distinguish instantaneous samples, interval totals,
interval averages and cumulative counters. Record measured, estimated, derived or forecast origin
separately. Missing data is unknown. An average of 2 kW over 30 minutes means 1,000 Wh.
An instantaneous 2 kW sample alone cannot establish that energy. Preserve flow direction explicitly.

## Acceptance criteria and remaining work

- Build and test Domain without a provider. Register a synthetic third plugin without editing Domain.
- Run two sources of one plugin. Verify distinct provenance, replay safety and corrected readings.
- With a fake clock, throttle one plugin while another progresses. Cancel a watch and verify cleanup.
- Verify equivalent inputs in W and kW normalise identically and incompatible dimensions fail.
- Migrate existing provider identities and verify restored readings keep their provenance.

## Adding a feed

1. Add a SwiftPM library target depending on PluginAPI and GridLessCore. GridLessHTTP is optional.
2. Declare a unique discriminator and adopt PullPlugin, PollPlugin or WatchPlugin. Return
   validated Observation values. For a new connection, register an instance with its persistent
   UUID through Dispatcher.register. The host supplies that UUID.
3. Implement a CommandPlugin companion. Register the companion in Sources/gridless/Integrations.swift. Add a dedicated test target with
   synthetic transport fixtures. Check malformed payloads, cancellation and unit conversions.
4. Run make check and swift run gridless plugins. See Tests/DispatcherTests for a synthetic feed.

Each source can report many device channels. The [event model](events.md) defines supported
metrics and sampling semantics. Existing short names octopus and tesla preserve provider identity.
The dispatcher takes explicit ticks for recurring polls, bounded historical windows for pulls
and a caller-owned task for a watch. Poll retries honour numeric Retry-After values. Poll schedules
are in memory. Automatic watch reconnection, persistent schedules and gap repair remain future work.

## Secrets

The host injects an asynchronous lookup for one connection. GridLessCredentials stores a
non-synchronising generic password in macOS Keychain under a service scoped to the discriminator
and an account scoped to the source UUID. Resolve it for each operation and fail closed.
Keep secrets out of process arguments, settings, SQLite, CloudKit, exceptions and logs.

### Heat pump efficiency

Use a single logical device with category `heat-pump` for each measured system
boundary. Report inbound `electricalEnergy` on `electricity-input` and outbound
`thermalEnergy` on `heat-output`, both as measured interval totals in Wh.
The source, device, start and duration must match. Use identical system boundaries
for both measurements, including any auxiliaries covered by the electricity meter.
Never combine per-zone estimates with a whole-system reading.

The dashboard sums only pairs from the latest reported UK day and shows the
matched duration. COP is total heat divided by total electricity over that
coverage. Zero electrical input leaves COP undefined. The current Cosy status
query provides temperatures, not energy measurements.

Instantaneous pump power uses the same `electricity-input` channel with inbound
active power in W. A weather station can post measured instantaneous temperature
in °C on `outdoor-air`. GridLess prefers a single directly measured outdoor stream
over model estimates and declines to pick between multiple competing streams.
Preserve each device timestamp. Avoid treating household load as pump power.

### Site interval energy

A distribution device can report `site-grid` and `battery` inbound and outbound
totals, and `solar` outbound generation. Preserve the interval's original start,
duration and Wh value. The site day view sums only contiguous channels spanning
a whole UK day. It retains discrepancies against meter readings. Supplier totals
remain the source for supplier bills.

The household projection sums `load-from-grid`, `load-from-battery` and
`load-from-solar` when all three are complete. Only use mutually exclusive sources
for these channels. Direct battery input and grid export take precedence over
the corresponding sums of components. Derived totals are never posted back as
measurements.

### Native plugin preferences

Conform to `ConfigurablePlugin` to declare a static `PluginPreferences` schema
and validation against the previous non-secret values. Fields can be text,
toggle, credential or password. The host renders registered schemas, discards
undeclared keys and rejects duplicate field IDs. Credential and password values
are written to Keychain with the provider discriminator and connection UUID.
Only text and toggle values belong in defaults. Do not include secrets in
validation errors. Each local adapter is registered in LocalFeeds and restarts
independently. Executable plugin manifests do not receive Keychain access.

## Price selection and daily analysis

Built-in providers can conform to `HouseholdRates` to narrow published tariff
bands at a given instant. The host verifies agreement dates and whole-interval
price coverage. It never changes the rates saved by the provider.

The initial Swift `DailyLoadModel` interface accepts ordered daily kWh values
from one site. LoadInsights runs the built-in candidates over identical windows.
This package interface is separate from external process discovery. Installing
a command plugin does not execute it on dashboard refresh.
