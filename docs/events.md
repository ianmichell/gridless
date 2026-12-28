# Event journal and energy accounting

SQLite schema 3 records immutable facts in local sequence order. Each event has a UUID, a
stream and stream version, a stable event name, a payload schema version, effective and posted
Unix seconds, a correlation UUID and an optional link to the prior event. Version 1 payloads
are JSON. Unknown schema versions fail closed. Keep decoders for older schemas when adding new ones.

## Observation identity

A stream combines the provider discriminator and source UUID with the device UUID, point
channel, metric, relative direction and sampling kind. UTC start selects the observation
within a stream. The device category and optional site UUID travel with the point. Device
channels are stable configuration keys. A three-phase meter might use phase-1 through phase-3.
The same point may be observed by multiple sources.

Metric and MeasurementKind in GridLessCore define the available dimensions and sampling rules.
The event includes the canonical unit. Signed net values are positive inbound. Individual
inbound and outbound quantities use nonnegative magnitudes. Electrical and thermal energy
use Wh with distinct metric IDs. Cumulative register snapshots require differencing before
reporting usage. Instantaneous power is in W. No energy is inferred from an isolated sample.

## Replay

- The first reading appends measurement.recorded. Replaying the current value is a no-op.
  A change appends measurement.corrected linked to the prior event. The previous value remains
  in history. Provider revision ordering for stale out-of-order corrections is still open.
- Store.measurements(through:) selects the most recent revision at each sample key visible
  at that local sequence. Store.events(after:) returns the original journal in commit order.
- An explicit EnergyTransfer moves a positive integer number of mWh between distinct account
  UUIDs. One energy.posted event yields equal and opposite postings. Supplying the same command
  UUID and content is idempotent. A reversal appends energy.reversed once. Store.balances
  sums both sides of the history. Never post a transfer just because a meter observed a value.
- For example, a charger reporting 7,200 Wh and a car reporting 6,700 Wh describe two points.
  Keep both observations. The 500 Wh difference requires reconciliation before assigning losses.
- A SQLite transaction commits a batch and its cursor together. Triggers reject updates,
  deletes and replacement inserts. Operational cursors, cooldowns and acknowledgements remain
  separate. These safeguards prevent accidental writes and do not make the file tamper-proof.

## Migration

Opening a v1 or v2 file imports its surviving rows with the migration time as posted time.
Older overwritten values cannot be reconstructed. The original table remains as legacy_readings.
The import preserves source aliases, effective times and acknowledgement state. It assigns
device aliases from source UUIDs and maps old flows to channels. New stream keys replace the
prototype CloudKit record names. Live sync has not been enabled. Back up before an upgrade.

## Tariffs

Supplier verification appends a tariff.history snapshot of the selected meter's direction and
agreements. A tariff.rates snapshot contains dated published unit prices. Identical responses
are no-ops. The local source namespace separates meters. The snapshot effective UTC timestamp
records when it was observed. Agreement and rate periods carry their own historical boundaries.
These events are excluded from the measurement and energy projections.

### Concurrent readers

The local SQLite ledger uses write-ahead logging so a dashboard replay can keep
a consistent snapshot while the dispatcher commits new readings. Keep the live
database and its SQLite sidecar files together on local storage. Use the backup
command to publish a standalone, integrity-checked snapshot to iCloud Drive.
