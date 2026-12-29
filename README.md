# GridLess

Understand when your home draws power from the grid, what it costs and how much you could save by shifting demand.

GridLess is a local-first home energy project for Apple Silicon Macs, written in Swift. Import half-hourly electricity readings and explore your home’s energy use offline.

## Status

Swift 6 package for macOS 14+. Run `swift run gridless plugins` to list integrations offline. The CLI supports database setup, backups and [named meters, weekly charts, half-hour inspection and tariff history](docs/octopus.md). See the [API capability guide](docs/octopus-capabilities.md) and [roadmap](ROADMAP.md).

## Desktop and menu bar

After importing meter readings and their tariff agreement, run `make app` and
`open .build/GridLess.app`. This creates an ad hoc signed development build.
The menu bar opens the latest saved day. Choose **Electricity** to explore a different
day, week, month or year. Missing readings stay distinct from measured zeroes.

**Customise** sets visible cards and optional sensor refresh every 5, 15 or 30 minutes
while the dashboard is open. The default is manual. **Refresh sensors** requests
the selected feeds (grid demand, heating, both in that order, or neither). macOS may ask
for Keychain access. A feed failure stops scheduled refresh. Reload (⌘R) reads local data.
The sidebar chevron switches between names and icons and remembers the choice.
Tariffs shows a midnight snapshot for the displayed meter day. Power flow estimates
hourly cost or export earnings at the sampled net grid power using published gross
prices at that instant. A range shows alternative bands. Standing charges, dispatch
adjustments and rewards are excluded. This estimate is never posted to the ledger.

Weather is optional. Town searches send the town name to [Open-Meteo](https://open-meteo.com/).
The selected town stays in Application Support. The visible card requests weather using
rounded coordinates, caching successful forecasts in memory for 15 minutes.
The current outdoor temperature is saved as an estimate in the local ledger,
without place names or coordinates. Heating shows recent household or direct
pump power with the latest preceding zone reports and outside temperature
within 15 minutes. Hover over temperatures for timestamps. Future forecasts
are excluded. A dedicated outdoor sensor takes precedence when available.
Weather data by [Open-Meteo](https://open-meteo.com/) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
The free endpoint is for non-commercial use.

## Commands

Use `gridless <plugin> <command> [arguments]` and `gridless <plugin> --help`.
Sampling takes an explicit target. Use `octopus sample import`, `octopus sample export`
or `tesla sample live` (use `tesla sample load` for household demand alone).
See [local executable plugins](docs/plugins.md) for third-party feeds and analysis.

## Tesla energy site

This developer build uses an EU Fleet API application registered for
`https://gridless.oneka.co.uk` with the exact redirect `http://localhost:8765/callback`.
Select Authorisation Code and Machine-to-Machine and Energy Product Information only.
See [Tesla onboarding](https://developer.tesla.com/docs/fleet-api/). For an independent
deployment, change the partner domain in SiteSetup.swift to a domain you control
and host your own public key there.

Run `.build/release/gridless tesla setup`. Enter the Tesla developer Client ID and
Client Secret at the hidden prompts. Never put them in a command or paste them into chat.
GridLess registers the partner domain on first setup, then opens the default Mac
browser. Sign in to Tesla there within five minutes. One site is selected automatically.
If several are returned, choose its list number. Reconnecting preserves the existing site.

The client secret is used in memory during setup only. The user session is stored in
Keychain and renewed on demand. Run setup again if authorisation expires or is revoked.
Run `.build/release/gridless tesla check` for an offline Keychain check.
Existing manual tokens still work until reconnected. No access token or site ID is
needed at the prompt.

Run `.build/release/gridless tesla equipment` to check site installation date
and reported equipment models. This uses one site read and does not request
vehicle access or display serial numbers.

Choose **Devices → Read site** or run `.build/release/gridless tesla sample live`.
Both request one [site snapshot](https://developer.tesla.com/docs/fleet-api/endpoints/energy)
through the dispatcher with a shared 15-minute cooldown. Check [Fleet API billing](https://developer.tesla.com/docs/fleet-api/billing-and-limits)
before use. GridLess never wakes vehicles or sends device commands.

**Devices → Site power → Tesla collection** defaults to Manual. Choose 15, 30 or
60 minutes to start immediately and continue while the app runs, including in
the menu bar. Quit the app or select Manual to stop. Each interval starts after
the last operation finishes. Missed intervals are skipped. The first eligible
slot after 04:00 UK time checks the previous seven completed days, fetching at
most one missing day instead of a snapshot. A complete week makes no API call.
The shared cooldown can defer a slot. Other errors and exhausted monthly budgets
switch collection to Manual. Site collection is independent of Octopus refresh.

After a CLI read, reload the app with ⌘R. Site power appears on Overview after the
first saved reading. The dashboard currently also requires verified meter history.

The Overview power flow combines an illustrated site and dated meter totals.
Moving dots show direction only. Home, battery and solar share one site snapshot.
When the grid meter has a newer reading, its timestamp appears separately and
its value drives the grid arrow and number. The two samples may not balance.
Motion stops after an hour or with Reduce Motion enabled. Devices → Read charger
or `gridless tesla sample charger` makes one separate [charger status read](https://developer.tesla.com/docs/fleet-api/endpoints/energy)
under the shared cooldown. Its timestamp is local receipt time. Multiple connectors
are combined only if every reported connector has power. The charger is a separate
measurement and is never added to home load. Missing charger data stays blank.
An arrow towards the home indicates supply, an arrow away indicates export or
charging. Dashes mean unavailable at that timestamp. Open Devices for individual
channel timestamps, the schedule and history imports.

For a bounded backfill, select a completed UK date in Devices and choose
**Check four days ending here**. The dispatcher checks up to four days newest first,
waiting 30 seconds after each check. The queue survives app restarts and runs
independently of the live setting, even in Manual mode. On launch, a pending batch takes the first site slot.
Scheduled snapshots continue during longer queues. The dispatcher handles a
finite installation queue as successive four-day batches, newest first, with
the same spacing across batch boundaries. Successful days leave the queue.
A stopped queue can be resumed or cancelled in Devices. Live and charger requests reserve 15 minutes. History
reserves 30 seconds. Existing deadlines and server backoffs still apply.
Cancel stops pending days. Each check skips a complete day and stops the batch
on incomplete coverage or failure. The CLI equivalent for a single day is
`gridless tesla history YYYY-MM-DD --if-missing`.

Power bars scale to the largest displayed magnitude. Battery percentage uses a fixed
0–100% scale. Positive site grid power means import and positive battery power means
discharge. Missing channels retain their own last reading and timestamp. Never add
the site grid estimate to the supplier meter totals.

### Today’s import cost

Choose **Devices → Read today** or run `gridless tesla today`. The same site
budget and cooldown apply. Enable the two-hour option under Devices to use an
existing scheduled snapshot slot for intraday history. This can leave a longer
gap between live snapshots. Manual collection stays manual.

Power flow shows the site’s continuous five-minute import from UK midnight to
the displayed cutoff. The last five minutes are left for publication. A gap ends
the total. No live wattage is extrapolated. Each interval uses its own published
VAT-inclusive unit rate, with a range when several bands could apply. Missing
prices leave energy visible and the estimate unavailable. Export credits, standing
charges, smart dispatch adjustments and rewards are excluded.

The Octopus plugin recognises the IOG-SMB household window from
[Intelligent Octopus Go](https://octopus.energy/smart/intelligent-octopus-go/).
It uses the night price from 23:30 to 05:30 London time and allows either
household price at other times because smart charging can extend the discount.

### Home consumption insights

**Today’s outlook** on Overview estimates home use and grid imports by midnight.
Select it for the hourly profile, historical errors and ranges. It needs current
site intervals and 56 comparable days. Hide it in Customise.

**Insights** compares the last complete home day with estimates from three local
models. The [evaluation notes](docs/insight-models.md) explain training and
coverage. Household consumption includes energy supplied by solar and storage.

### Compare a site day with the meter

After the first site sample, choose **Devices → Import site history** and a completed
UK date. Alternatively run `.build/release/gridless tesla history YYYY-MM-DD` and
reload with ⌘R. The plugin requests one day from Tesla's calendar history endpoint.
For a seven-day lookback, run `.build/release/gridless tesla history YYYY-MM-DD --next-missing`.
The date is inclusive. GridLess scans saved days newest first, requesting at most
one day per run with a 30-second history cooldown. A day qualifies for skipping
when each recorded five-minute energy stream covers every slot. Entirely absent
optional channels cannot be detected. To refresh a specific day or get past a
persistent gap, omit the flag and specify the date directly. A complete week
uses no request allowance.

Under Devices, choose a recorded day to see the seven days ending on that date.
Switch between home consumption, solar and grid import. Weekly totals and daily
averages require seven complete days from the same site and source.

The ledger stores each five-minute bucket as reported in Wh. The site chart
shows Wh at that resolution. The dashboard computes kWh totals only for complete
channels (276, 288 or 300 slots depending on UK clock changes). Home supply components and site totals can overlap. GridLess never adds these
to supplier energy or fills missing meter slots. The comparison requires complete
meter import coverage. Use the recorded day picker to revisit imports offline.

### Local request budget

`.build/release/gridless tesla budget` shows the local UTC month's site read attempts.
Append a whole number to change the monthly cap (zero pauses site reads). The initial
cap is 3,000 across live and historical reads. Backfills use the same allowance.
Both sample and history requests count, including failed attempts. Rejected requests
do not count. Changing the limit preserves usage. The counter starts with this version
and covers one local ledger. It cannot track other installations, login, discovery,
token renewal or Tesla's billing rules. Keep a separate spending limit in Tesla's portal.

## First live test

From this checkout, build once and keep using the same executable for Keychain access.

```sh
swift build -c release
.build/release/gridless octopus setup import
.build/release/gridless octopus sample import
.build/release/gridless octopus summary
```

Setup prompts in Terminal for the 13-digit **import** MPAN, meter serial and API key.
All input is hidden. The key goes into the login Keychain. The MPAN, serial, random source
alias and sample date stay in ~/Library/Application Support/GridLess/Octopus.plist.
Setup makes no HTTP calls. Repeating it for the same meter replaces the key.

In this first test, only `octopus sample import` contacts the provider. It asks once for the UTC calendar day three
dates before setup. The limit is 48 half-hours and one page. A UK summer day starts at a
different UTC time, so this is a test window rather than a local billing day.
A successful response, including an incomplete or empty day, is cached. Repeating the command
then uses local data. The summary reports observed kWh and coverage. It never queries Tesla.

Manual Octopus reads have a five-second local cooldown per source. A 429 without a usable retry time pauses reads for 15 minutes. There is no automatic retry. If the provider
reports a rate limit, respect its longer waiting period before attempting another request.
Each `octopus backfill --previous` request covers at most one earlier week. No background collection is enabled.


## After the first sample

```sh
.build/release/gridless octopus inspect
.build/release/gridless octopus backfill
.build/release/gridless octopus chart
```

Inspect and chart work offline. Backfill requests up to seven UK days in one page if
intervals are missing. See [Octopus commands](docs/octopus.md) for export meters and tariffs.

## Development

Start with the [architecture](docs/architecture.md) and the handoff in the roadmap. Use Swift 6 and Swift Package Manager. Keep each milestone independently testable.

## Privacy

Keep credentials in macOS Keychain and household records outside the checkout. Use synthetic test data only. Review staged files before publishing, including fixture contents. Integrations are read-only. No external AI service is required.

## Local setup and backup

Run from the checkout with Xcode and iCloud Drive enabled.

```sh
swift test
swift run gridless init
swift run gridless backup
```

The live file stays in ~/Library/Application Support/GridLess/GridLess.sqlite. Backup uses SQLite VACUUM INTO and checks integrity before placing a new standalone copy in iCloud Drive/GridLess/Backups. Finder shows upload status. Copies contain household data in ordinary SQLite format. No automatic pruning is enabled, so review storage periodically. A snapshot does not include Keychain items.

### Optional daily backup

After verifying a manual backup, install the release binary and schedule at 03:15 local time. Run once as your login user.

```sh
swift build -c release
base="$HOME/Library/Application Support/GridLess"
agent="$HOME/Library/LaunchAgents/local.gridless.backup.plist"
mkdir -p "$HOME/Library/LaunchAgents"
install -m 700 .build/release/gridless "$base/gridless"
cp Operations/local.gridless.backup.plist "$agent"
plutil -replace ProgramArguments.0 -string "$base/gridless" "$agent"
launchctl bootstrap "gui/$(id -u)" "$agent"
launchctl kickstart "gui/$(id -u)/local.gridless.backup"
```

Check for a second snapshot in Finder. Inspect `launchctl print "gui/$(id -u)/local.gridless.backup"` for exit status. Background iCloud access can differ from Terminal permissions. To disable, run `launchctl bootout "gui/$(id -u)" "$agent"` in the same shell and move the installed plist out of LaunchAgents.

### Restore

Stop GridLess and disable scheduled backups. Download the desired snapshot in Finder. Move the existing database and any matching -wal and -shm files together to a separate recovery folder. Copy the snapshot into the local GridLess folder as GridLess.sqlite. Run gridless init to check schema compatibility. Keep the recovery folder until you have verified the restored data.

## Contributing

Start with [CONTRIBUTING.md](CONTRIBUTING.md), the [Swift coding standards](docs/coding-standards.md)
and the [provider plugin design](docs/plugins.md). Run `make check` before submitting a change.

## Builds

[GitHub Actions](https://github.com/ianmichell/gridless/actions/workflows/swift.yml) runs the
quality checks, builds the release CLI and checks plugin discovery on macOS. Pushing a version
tag beginning with `v` also creates a downloadable workflow artifact for 14 days. It contains
a command-line build for the runner architecture, the licence and SHA-256 checksum. Run
`shasum -a 256 -c SHA256SUMS` in the extracted artifact directory. These builds have no
Developer ID signature or notarisation.

## Licence

GridLess is licensed under the [Apache License, Version 2.0](LICENSE).

## Troubleshooting HTTP 401

Run `.build/release/gridless octopus check` and paste a manually selected API key at the
hidden prompt. This compares locally and asks before replacing a different Keychain value.
It does not contact Octopus or change the sample cooldown. Matching values cannot confirm
that the key is active or belongs to the configured meter.

Only after confirming a 401 and correcting the key, use
`.build/release/gridless octopus sample import --retry-after-401` for one immediate manual retry.
Earlier builds stored only a deadline, so the flag relies on your confirmation for that
first legacy attempt. Never use it after a rate limit.

### Updating supplier readings

Select **Electricity → Update meters** or run `.build/release/gridless octopus recent`.
This checks the last seven completed UK days and requests missing intervals for each
configured direction. The live sensor button does not update delayed billing readings.

For a short code tour, [follow a single site reading](docs/architecture.md#follow-a-single-site-reading)
from its command to the dashboard. The [model catalogue](docs/insight-models.md)
describes future analysis only.

### Optional local feeds

In GridLess → Settings (Command-comma), configure either device by private IPv4 address.
Leave unused addresses blank. The dispatcher reads every ten seconds after
completion. Only the latest sample is held in memory. Local samples expire
after 30 seconds and do not enter the event ledger. Apply again to reconnect
after failure. Existing Fleet collection and its request budget remain separate.

- Gen 3 Wall Connector uses HTTP on a trusted LAN. Connection comes from
  `vehicle_connected`, independently of current. The optional single-phase
  estimate assumes unity power factor. Leave it disabled for three-phase devices.
- Compatible Powerwall gateways require an independently verified SHA-256
  certificate fingerprint (hex without separators), local customer email and
  gateway customer password. Enter these only in the app. The local plugin
  uses Keychain and pinned HTTPS. It does not use Tesla account credentials.
  Gateway firmware and network configuration can restrict access. No controls
  or installer actions are supported.

These community-documented interfaces are described by
[pyPowerwall](https://github.com/jasonacox/pypowerwall) and
[Home Assistant](https://www.home-assistant.io/integrations/tesla_wall_connector/).
