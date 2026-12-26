# Provider plugins and the canonical model

GridLess uses SwiftPM targets registered at build time. Use `swift run gridless plugins` to inspect
the host catalog without starting a network request. A plugin implements one or more protocols
from PluginAPI. Only the executable imports both concrete plugins.

## Dependencies

Arrows mean imports. The host is the composition root.

```text
Host → Dispatcher → PluginAPI → GridLessCore
Host → OctopusPlugin → PluginAPI
Host → TeslaPlugin   → PluginAPI
Host → GridLessStorage → Dispatcher (Ingestion) + GridLessCore
CloudKitAdapter → GridLessCore
```

GridLessCore imports no GridLess module. PluginAPI defines capabilities and request/result types.
The dispatcher receives registered instances and an ingestion interface from the host. Neither
the dispatcher nor a plugin imports a concrete peer. Analytics consumes canonical observations.
A new feed for existing quantities needs a plugin, tests and host registration only.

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
3. Add the type to the catalog in Sources/gridless/Integrations.swift. Add a dedicated test target with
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
