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

## Physical checks

Build once and use the same release executable for these commands. A rebuilt binary may
prompt for access to the existing login Keychain item. Only allow a build you trust.
Run each live command separately, observing the displayed deadline.

```sh
.build/release/gridless octopus pair-export
.build/release/gridless octopus sample export
.build/release/gridless octopus tariffs discover --meter export
.build/release/gridless octopus cosy status
.build/release/gridless octopus cosy cached
```

Pairing requires a single active export point on the same property and physical meter
as the configured import. A new source UUID and Keychain item keep the directions
separate. A previously orphaned sample stays excluded. If pairing is ambiguous,
use manual setup with the supplier's confirmed export details. Check the totals against
the supplier portal for the pinned UTC day. Compare the heating timestamps and values
with the app. A stale reading does not establish current operation.

## Bounded history

After checking the first week, use `gridless octopus history 4` to import up to four
weeks on one meter. Append `--meter export` to select the paired export point.
The dispatcher waits 30 seconds between weekly pages and stops on an incomplete
week or error. Rerunning finds the first incomplete week from the ledger.
Check the meter installation date and any unresolved gap before requesting older data.

## Multi-rate tariffs

Pass one of `day`, `night`, `ev-device-peak` or `ev-device-off-peak` after
`gridless octopus tariffs rates` for four-rate EV products. Each call reads one
public page for the pinned week. Use `gridless octopus tariffs` to review stored bands.
Validity dates describe publication periods. A band alone cannot assign a price
to a half-hour, identify a qualifying EV charge or establish a final bill.

## Session records

`gridless octopus sessions` lists the local journal projection. With a supplier
campaign slug it fetches the first 20 campaign events and records reported participation.
The response does not prove the type of reward, token balance or bill credit.
Account-specific availability is unverified. Manual entries use a separate namespace.

To record a confirmed window offline, use `gridless octopus record-session ID KIND START END yes|no|unknown [TOKENS|-] [PENCE|-]`.
Choose a short, non-personal ID. Use UTC ISO 8601 timestamps with seconds and a Z suffix.
Kinds are powerDown, powerUp, happyHour, freeElectricity and other. Participation refers
to the particular window. Enter signed token changes and confirmed credit in pence.
Use a dash for unknown amounts. Reuse the ID with the complete corrected record to
append a revision. This command never opts in, books slots or controls hardware.

See the [Octoplus terms](https://octopus.energy/Octoplus-terms-and-conditions/).
Record Power Down participation separately from a subsequent Happy Hour booking.
For linked participating meters the reduction calculation can include export.
Happy Hour credits depend on imports during the booked window and the applicable
cap. Other promotions may use different baselines. Preserve the underlying meter
readings and wait for supplier confirmation before recording any award.

## Comparing calendar months and resuming around gaps

Run `gridless octopus monthly` and `gridless octopus monthly --meter export`
offline. Each row shows the observed kWh and actual/expected half-hours in the full UK
calendar month, including both clock changes. Boundary months may be incomplete.
Compare like dates with the supplier. A missing interval contributes no energy to
the observed total and remains distinguishable from a measured zero.

Use `gridless octopus history 4 --ending-on YYYY-MM-DD --meter export` to select
four consecutive UK weeks ending on that day, newest first. Already complete
weeks require no network request. Dated export batches can pass gaps, leaving
them visible. Dated import batches and ordinary history stop on an incomplete week.
All batches stop on errors. Use an earlier end date for the next batch.

## Updating recent meter data

Use **Electricity → Update meters** or `gridless octopus recent` for the seven
completed Europe/London days ending yesterday. The dispatcher spaces reads for
each configured direction. Complete weeks need no network requests. Gaps outside
that window require explicit history. The command refuses ambiguous meter choices.
Published data can lag behind the meter. An absent half-hour remains a gap.

An explicit `history --ending-on` date may be later than the setup sample if the
chosen UK day has ended. The original sample stays pinned for repeatable diagnostics.
