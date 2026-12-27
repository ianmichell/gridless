# Octopus data guide

The public UK schema describes possible fields. Each account, device integration and permission
set determines what is actually returned. GridLess uses no equipment commands.

## Available in the CLI

Prefix each command with `gridless octopus`.

| Question | Command | Limits |
| --- | --- | --- |
| How much grid electricity crossed this meter? | `inspect YYYY-MM-DD`, `chart YYYY-MM-DD` | Offline. The chart ends on the specified UK day. Inspect lists the half-hours for one day. |
| What came before the sample? | `backfill --previous` | One selected meter, one data page. Walk back through complete weeks to the first gap. |
| Which direction and agreements does Octopus report? | `tariffs discover` | Uses a short-lived session. Filters down to the configured MPAN and meter. No customer name, address or account number requested. |
| Can I use REST instead? | `tariffs account` | Uses a hidden account prompt. Retains the selected direction and agreements only. |
| What prices were published? | `tariffs rates`, then offline `tariffs` | Standard or individually selected EV bands for the original sample week. Does not infer dispatch discounts, standing charges, VAT rounding or a bill. |
| What is the heat pump doing? | `cosy status` | Resolves the account using the configured active import meter. Displays last reported mode, activity, zone temperatures and target with individual timestamps. Caches supplier device and zone labels with the readings. These labels are included in local database backups. Report counts do not establish physical sensor counts. No polling. |

GraphQL operations exchange the Keychain API key for a temporary session via
[obtainKrakenToken](https://docs.oegb-kraken.energy/graphql/reference/mutations/#api-mutations-obtainkrakentoken)
using the [APIKey input](https://docs.oegb-kraken.energy/graphql/reference/input-objects/#api-io-obtainjsonwebtokeninput).
Cosy and campaign reads use a property lookup and one data query. Other discovery commands use one query. Authentication is the only mutation. No refresh token is
requested. No token, raw response or account number is written to the journal.
GridLess spaces manual reads five seconds apart per source. This local choice does not predict the remaining GraphQL points. Server deadlines take precedence. See
[query limits and deprecations](https://docs.oegb-kraken.energy/graphql/guides/basics/).

## What the API can tell us next

- **Heating.** The [devices query](https://docs.oegb-kraken.energy/graphql/reference/queries/#api-queries-devices)
  exposes [SmartFlexHeatPump](https://docs.oegb-kraken.energy/graphql/reference/objects/#api-objects-smartflexheatpump)
  and [its reported status](https://docs.oegb-kraken.energy/graphql/reference/objects/#api-objects-smartflexheatpumpstatus).
  Maximum kW describes capacity. It cannot establish instantaneous draw. Zone labels may change.
  Map them to stable channels before storing time series. Mode and activity need categorical
  events. A setpoint is a requested temperature, separate from the measured temperature.
  Avoid the deprecated heatPumpDevice and heatPumpStatus queries.
- **Efficiency.** The [Cosy app](https://octopus.energy/blog/cosy-controls/) shows electrical
  input, heat output, COP and seasonal efficiency. Historical access to these via a supported
  customer API is unconfirmed. For a valid ratio, sum measured heat delivered and divide by
  measured electrical input over matching boundaries and time windows. Exclude missing periods
  from both sides. Never substitute whole-house grid imports for heat-pump input.
- **Smart EV charging.** [Planned dispatches](https://docs.oegb-kraken.energy/graphql/reference/queries/#api-queries-flexplanneddispatches)
  describe intent. [Completed dispatches](https://docs.oegb-kraken.energy/graphql/reference/queries/#api-queries-completeddispatches)
  are documented with a 12-hour delay. Compare delivered intervals with statements before
  treating them as discounted. Neither feed alone establishes billed prices. Supported
  [vehicle status](https://docs.oegb-kraken.energy/graphql/reference/objects/#api-objects-smartflexvehiclestatus)
  may include signed charging power in kW and state of charge.
- **Finer grid data.** `gridless octopus sample live` records the latest signed grid demand from a linked Home Mini as instantaneous net power. [Smart meter telemetry](https://docs.oegb-kraken.energy/graphql/reference/queries/#api-queries-smartmetertelemetry)
  needs a linked consumer access device and meter device ID. The
  [payload](https://docs.oegb-kraken.energy/graphql/reference/objects/#api-objects-smartmetertelemetrytype)
  differentiates cumulative Wh, interval change and demand in W. Preserve timestamps and
  sampling semantics. Do not sum cumulative registers or add a second view of the same flow.
- **Storage and generation.** [SmartFlex inverter telemetry](https://docs.oegb-kraken.energy/graphql/reference/objects/#api-objects-smartflexinvertertelemetry)
  describes battery, grid, inverter, solar and site data for compatible registrations. No
  assumption is made that a Powerwall is registered or accessible via this integration.

## Model checks

The synthetic household replay test combines eight streams across a UK autumn clock change.
It replays the batch, corrects one thermal interval and reopens SQLite. The authoritative grid
report must exclude the second grid feed and downstream loads. No automatic ledger transfer
is created from any observation. This test does not certify live Cosy data availability.
