# Octopus CLI

Build with `swift build -c release`. Run these examples from the checkout.
Existing Octopus.plist setups keep their UUID, sample date and Keychain entry as the
default import meter. New setups use XML property lists. Avoid editing meter identifiers
in a configured file because the UUID links observations, the key and collection progress.

## Read local data

```sh
.build/release/gridless octopus meters
.build/release/gridless octopus summary
.build/release/gridless octopus inspect
.build/release/gridless octopus chart
```

The summary covers the original UTC sample. The chart shows the seven Europe/London
calendar days ending on that sample date. Inspect defaults to the last UK day. Pass
`inspect YYYY-MM-DD` for any stored day. Use `chart YYYY-MM-DD` for a week ending on that day. Local offsets and UTC timestamps
distinguish repeated times when clocks go back. A dash denotes unavailable data.
Totals use only observed half-hour electricity intervals for the selected source,
device, channel and direction. Clock changes can produce 46 or 50 half-hours.

## Fetch the week

```sh
.build/release/gridless octopus backfill
```

Use `backfill --previous` to walk backwards through complete weeks and request the first
incomplete week. Each invocation can import at most one more week. A persistent gap will
keep that week selected. Inspect the gap before trying again.

The default backfill skips a complete week. Otherwise it requests one page covering the first
through last missing interval, including any readings between gaps. The original sample
checkpoint stays intact. Unchanged intervals are idempotent and revised values append
correction events. A second page or malformed response aborts the batch. Incomplete days
remain visible. There is no automatic retry, polling, Tesla query or background sync.

## Configure additional meters

```sh
.build/release/gridless octopus setup export --meter outgoing
.build/release/gridless octopus sample export --meter outgoing
.build/release/gridless octopus chart --meter outgoing
```

Without an alias, export setup uses the name `export`. Sampling picks the unique meter
in the requested direction. If several match, pass `--meter NAME`. A conflicting direction
fails before the request. Other commands default to the original meter.

Use import or export according to the MPAN. The provider calls both directions consumption.
Each named connection has its own identifiers, Keychain entry and history. Choose a short
lowercase alias using letters, digits and hyphens. Append `--meter NAME` to select it.
The default import continues to work without a flag. Unconfigured sources remain in the
event log and are excluded from reports. Never infer direction from a small reading alone.

## Tariffs and verification

```sh
.build/release/gridless octopus tariffs account
.build/release/gridless octopus tariffs rates
.build/release/gridless octopus tariffs
```

Run these separately. Manual provider requests share a five-second per-source cooldown. A 429 without a usable retry time pauses requests for 15 minutes.
A later server Retry-After deadline takes precedence. The CLI prints the next allowed time
if you run a command too early. The last command is always offline.

Alternatively, `tariffs discover` authenticates with the saved API key and requests agreements
through GraphQL. See the [API capability guide](octopus-capabilities.md) for Cosy and dispatches.

The account command prompts locally for the A- account number. It matches the configured
MPAN and serial and stores the direction and dated agreement codes only. It never stores
the account number or address. A direction conflict stops further collection and reporting
for that alias. Verify the configuration before proceeding.

The rates command requires one agreement spanning the week. It makes a public request for
the published VAT-inclusive standard unit prices. An empty publication leaves the cache unchanged and cannot establish a zero price. The inspector adds a p/kWh column where
a single agreement and rate cover the whole interval. These prices exclude standing charges,
smart charging adjustments and billing rounding. They cannot establish a final bill.

See the [Octopus REST examples](https://docs.oegb-kraken.energy/rest/guides/endpoints/)
for the account, metering and pricing interfaces.
