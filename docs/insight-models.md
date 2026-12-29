# Home energy insight models

## Intraday outlook

The dashboard uses consecutive completed five-minute intervals since UK midnight.
Home use combines direct grid, solar and battery supply. Site import is a separate
forecast including grid charging. Both use the same displayed observation cutoff.
Each forecast is a snapshot as of that cutoff, even if newer live watts exist.

For the last 56 complete comparable days within nine weeks, split each day at
the same time into observed and remaining kWh. Exclude 23- and 25-hour days.
For each of the final 28 days, fit least squares on the preceding 28 pairs and
compare its absolute error with predicting the median remainder. Refit the
lower-error method for today, with ties going to the median. A nonnegative
remaining prediction is added to measured energy. The displayed range extends
one empirical 80th percentile absolute error either side, floored at observed use.
Model selection uses those same errors, so this is an exploratory range, not
independent validation. The pace comparison uses the median at the cutoff.
The hourly chart shows means over the latest 28 comparable days.

## Implemented daily comparison

Insights uses one source and device over 84 consecutive UK calendar days ending
on the latest fully measured household day. Each day must have complete incoming
energy from grid, battery and solar. A missing channel or gap suppresses the
comparison. Calendar days may contain 23, 24 or 25 hours.

The trend compares the latest 28 days with the preceding 28, aligned by weekday.
A zero comparison mean leaves the percentage change undefined.

The local LoadInsights target fits on a rolling 56-day window and evaluates each
of the following 28 days in time order. A test day can enter the training window
only after it has been scored. The three models are a seven-day lag, the median
of eight matching weekdays, and least squares with an intercept and one-day and
seven-day lags. Singular fits use the seven-day lag. Negative predictions are
clamped to zero. The score is mean absolute error in kWh per day.

This is an exploratory replay of current corrected observations. Supplier delays,
backfills and revisions mean the inputs might have been unavailable in real
time. The comparison cannot establish prospective accuracy. A future evaluation
should save predictions before the target day and score them after settlement.
No trained parameters or estimates are written to the ledger. There are no
automated decisions, notifications or remote training jobs.

## What each feed can tell us

| Signal | Useful interval | What it measures | What to avoid |
| --- | --- | --- | --- |
| Supplier import and export | Half-hour totals | Grid exchange in Wh, separately in each direction | Treating grid imports as the home's full consumption |
| Home Mini | Timestamped power samples | Signed net grid demand in W | Multiplying an isolated reading by the time since the previous one |
| Tesla site | Interval energy when verified, otherwise timestamped snapshots | Home demand, solar production, grid exchange, battery flows and charge level | Counting the same boundary twice, treating daily totals as half-hourly, or summing percentages |
| Pump submeter | Interval energy or a regular power series | Electrical input attributable to the heat pump | Substituting its rated power, whole-home demand or the sum of individual zone temperatures |
| Heating reports | Original report times, preferably every 5–15 minutes | Zone temperature, target, activity and hot water | Combining cylinder and room temperatures, treating a requested setpoint as a measurement |
| Outdoor conditions | Hourly or finer, with observation and issue times | Modelled outdoor air now, direct station observations later | Using weather observed after a forecast was made as an input to that forecast |
| Prices and events | Effective intervals | Price bands, standing charges, VAT, smart slots, free periods and rewards | Treating advertised rates as a settled bill or assuming every household qualified |

These are analysis targets, not polling instructions. Prefer verified historical
interval feeds to frequent cloud calls. The dispatcher must enforce request budgets.

## Candidate models in priority order

| Question | First comparison | Candidate if it improves results | Evidence required and score |
| --- | --- | --- | --- |
| **How much power do we normally use at this time?** | Same weekday and local half-hour last week | Median and 10th–90th percentiles by weekday and slot over recent comparable weeks | Consistent household load history. Compare absolute error in kWh per slot and actual coverage of the range. Build a separate baseline for grid exchange. |
| **Are we using more than usual?** | Deviation from the slot median, scaled by median absolute deviation | Exponentially weighted moving average or cumulative sum of weather-adjusted residuals | Timely, complete observations. Require sustained excess and a minimum extra kWh. Evaluate false alerts per week, missed events and detection delay. Suppress stale feeds and known charging slots. |
| **How much will the home use tomorrow?** | Same day last week, then a rolling weekday average | Regularised linear regression with calendar, lagged load and forecast weather. Compare gradient-boosted trees and quantile regression later. | Forecast each slot and aggregate to daily kWh. Compare daily and slot mean absolute error, interval coverage and error on the coldest days. |
| **How does heating demand respond to the weather?** | Daily pump kWh against heating degree-hours | Piecewise linear regression with a fitted balance temperature, then a generalised additive model for nonlinear response | Pump input, indoor and outdoor temperatures, targets, activity, previous temperatures and hot-water cycles. Validate on held-out warm and cold periods. Report kWh per degree-hour and uncertainty. |
| **How quickly does the house lose heat?** | Observed room cooling rate when heating is off | Per-zone resistance–capacitance state-space model | Stable room identities, sufficiently long heating-off periods, outside air and heat delivery. Validate temperature error over 1–6 hours. Avoid interpreting incidental gains as insulation changes. |
| **How much solar will be available?** | Yesterday's generation at the same solar time | Clear-sky generation curve with cloud and irradiance correction | Verified generation intervals, panel characteristics and archived weather forecasts. Evaluate daylight kWh error and midday peak error. |
| **When will the battery reach reserve?** | Energy balance using usable capacity and current charge | Scenario simulation with household and solar forecast ranges, charge limits and efficiency | Time-aligned site flows, reserve and capacity. Compare charge error in percentage points and reserve-crossing time. Do not infer the configured reserve from an idle reading. |
| **Would shifting demand have saved money?** | Replay the actual day under observed prices | Constrained optimisation using forecast scenarios and a fixed end charge | Verified import and export prices, VAT, dispatches, event eligibility and losses. Compare actual and simulated net cost using information available at decision time. Keep results advisory. |

## When to start

1. **Audit the feeds first.** Show expected and observed intervals, longest gap, age,
   units, origin and clock alignment for every source. Identify meter changes and
   overlapping devices. Confirm Tesla history units and cadence against matching
   supplier days. Daily totals can support daily comparisons only.
2. **Choose the target explicitly.** Use home load for consumption and grid exchange
   for purchased electricity. Treat a missing interval as unknown and a measured
   zero as real. Preserve 46, 48 and 50 half-hour UK days and distinguish repeated
   times by UTC offset. Keep input power in W separate from interval energy in Wh.
3. **Check readiness per model.** Proposed starting checks are eight complete weeks
   with at least 95% usable slots per week, at least six comparable observations
   per weekday slot and a further two weeks reserved for evaluation. Increase the
   window for seasonality. Do not claim annual heating efficiency from one season.
   Revisit these thresholds with actual coverage before training.
4. **Replay in time order.** At each historical forecast origin, reconstruct only
   events known then, including the revisions and forecasts available at that point.
   Fit on earlier data and score on successive unseen weeks. Compare like-for-like
   coverage against the baseline, including high-demand and tariff-event days.
   Keep a final untouched period for the decision to adopt a candidate.
5. **Keep models replaceable and local.** Use analysis plugins, with the source
   selection, model version, data cutoff, horizon, units, confidence range and
   coverage recorded alongside each result. Keep derived outputs separate from
   measurements. Fall back to the baseline or show insufficient data if inputs
   are stale. No notifications until a silent evaluation demonstrates useful alerts.

## First useful report

For a selected date, show the household energy total, its usual range, the
half-hours contributing most to the difference, and the amount supplied by
solar, battery and grid where directly supported. Explain missing inputs.
Present measured causes separately from plausible associations. An EV charging
explanation requires an actual charging record, not just a large overnight load.
