import Charts
import LoadInsights
import SwiftUI

struct OutlookCard: View {
  let report: TodayInsight
  let open: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      CardHeader(title: "Today’s outlook", icon: "sparkles", tint: Palette.mint, action: open)
      Text("HOME BY MIDNIGHT · kWh").eyebrow().foregroundStyle(Palette.muted)
      Text(String(format: "%.1f", report.home.total))
        .font(.system(size: 40, weight: .bold, design: .rounded))
      Text(report.home.spreadLabel).font(.callout).foregroundStyle(Palette.muted)
      ProgressView(value: report.home.observed, total: max(0.001, report.home.total))
        .tint(Palette.mint)
      Text(
        String(
          format: "%.1f used  ·  %.1f expected to go", report.home.observed,
          report.home.total - report.home.observed)
      ).monospacedDigit()
      Text(report.home.pace).foregroundStyle(Palette.mint)
      Spacer(minLength: 0)
      if let grid = report.grid {
        Divider()
        Label(String(format: "Grid forecast · %.1f kWh", grid.total), systemImage: "bolt.fill")
          .foregroundStyle(Palette.blue)
      }
      Text("Based on readings to " + report.cutoff.uk("d MMM HH:mm") + " UK")
        .font(.caption).foregroundStyle(Palette.muted)
    }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
  }
}

extension IntradayForecast {
  fileprivate var spreadLabel: String {
    String(format: "Estimated range %.1f–%.1f kWh", range.lowerBound, range.upperBound)
  }

  fileprivate var pace: String {
    guard usual > 0 else { return String(format: "Usual use by now · %.1f kWh", usual) }
    return String(format: "%+.0f%% vs usual at this time", (observed / usual - 1) * 100)
  }
}

struct ForecastCards: View {
  let report: TodayInsight

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Today · readings through " + report.cutoff.uk("d MMM HH:mm") + " UK")
        .foregroundStyle(Palette.muted)
      HStack(alignment: .top, spacing: 16) {
        tile("Home use", report.home, Palette.mint, "house.fill")
        if let grid = report.grid {
          tile("Grid import", grid, Palette.blue, "bolt.fill")
        }
      }
      VStack(alignment: .leading, spacing: 12) {
        Text("When does the house use the most energy?").font(.headline)
        Text(
          String(
            format:
              "The last 28 comparable days peaked at %02d:00 on average · %.1f kWh in that hour.",
            report.peakHour, report.hourlyAverage[report.peakHour]))
        HStack {
          Label("Completed hours today", systemImage: "square.fill").foregroundStyle(Palette.mint)
          Label("28-day average", systemImage: "minus").foregroundStyle(Palette.amber)
        }.font(.caption)
        Chart {
          ForEach(report.observedHours.indices, id: \.self) { hour in
            BarMark(x: .value("UK hour", hour), y: .value("Home kWh", report.observedHours[hour]))
              .foregroundStyle(Palette.mint.gradient).cornerRadius(3)
          }
          ForEach(report.hourlyAverage.indices, id: \.self) { hour in
            LineMark(
              x: .value("UK hour", hour), y: .value("Average kWh", report.hourlyAverage[hour])
            )
            .foregroundStyle(Palette.amber)
          }
        }.chartXAxis {
          AxisMarks(values: [0, 4, 8, 12, 16, 20, 23]) { value in
            if let hour = value.as(Int.self) {
              AxisValueLabel { Text(String(format: "%02d:00", hour)) }
            }
          }
        }.chartYAxisLabel("kWh").frame(height: 155)
        if let peak = report.observedHours.indices.max(by: {
          report.observedHours[$0] < report.observedHours[$1]
        }) {
          Text(
            String(
              format: "Highest so far · %02d:00–%02d:00   %.1f kWh   (usual %.1f)", peak, peak + 1,
              report.observedHours[peak], report.hourlyAverage[peak]))
        }
        Text(
          String(
            format: "Battery supplied %.1f kWh of measured home use to %@", report.batteryKWh,
            report.cutoff.uk("HH:mm"))
        )
        .foregroundStyle(Palette.muted)
      }.padding(20).panel()
      Text(
        "Each estimate adds expected remaining energy to measured use. The model compares regression with the median remainder at this cutoff. Ranges use the 80th percentile of absolute errors in 28 historical tests. They aren’t guarantees. Grid imports include charging and overlap with home use."
      )
      .font(.caption).foregroundStyle(Palette.muted)
    }
  }

  private func tile(_ title: String, _ value: IntradayForecast, _ tint: Color, _ symbol: String)
    -> some View
  {
    VStack(alignment: .leading, spacing: 10) {
      Label(title + " by midnight", systemImage: symbol).foregroundStyle(tint)
      Text(String(format: "%.1f kWh", value.total)).font(.largeTitle.bold())
      Text(value.spreadLabel)
      Divider()
      Text(String(format: "%.1f kWh so far · usual %.1f", value.observed, value.usual))
      Text(value.pace).foregroundStyle(tint)
      let method = value.error < value.baselineError ? "Regression" : "Median remainder"
      Text(method + String(format: " · %.1f kWh mean error", min(value.error, value.baselineError)))
        .foregroundStyle(Palette.muted).font(.caption)
    }.padding(20).frame(maxWidth: .infinity, alignment: .leading).panel()
  }
}
