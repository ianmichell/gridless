import LoadInsights
import SwiftUI

extension DashboardData {
  /// A missing day, device change or incomplete component invalidates the comparison.
  func loadComparison(endingOn end: Date) -> Comparison? {
    guard let start = calendar.date(byAdding: .day, value: 1 - Comparison.days, to: end) else {
      return nil
    }
    let days = siteDays.filter { $0.date >= start && $0.date <= end }
    guard days.count == Comparison.days, let first = days.first else { return nil }
    var values = [Double?]()
    for (offset, day) in days.reversed().enumerated() {
      guard day.id.source == first.id.source, day.id.device == first.id.device,
        calendar.date(byAdding: .day, value: offset, to: start) == day.date
      else { return nil }
      values.append(day.householdKWh)
    }
    return Comparison(dailyKWh: values)
  }
}

struct Insights: View {
  let data: DashboardData
  private func title(_ id: String) -> String {
    switch id {
    case "weekly-lag-v1": "Same day last week"
    case "weekday-median-v1": "Eight-week weekday median"
    case "lag-regression-v1": "Regression · yesterday and last week"
    default: id
    }
  }

  var body: some View {
    let today = data.calendar.startOfDay(for: Date())
    if let report = data.todayInsight, data.calendar.isDateInToday(report.cutoff) {
      ForecastCards(report: report)
    }
    if let day = data.siteDays.first(where: { $0.date < today && $0.householdKWh != nil }),
      let result = data.loadComparison(endingOn: day.date)
    {
      VStack(alignment: .leading, spacing: 16) {
        Label("Home consumption · " + day.date.uk("d MMM yyyy"), systemImage: "house.fill")
          .foregroundStyle(Palette.mint)
        Text(String(format: "%.2f kWh", result.actual)).font(.largeTitle.bold())
        if let usual = result.scores.first(where: { $0.model == "weekday-median-v1" }) {
          let difference = result.actual - usual.lastPrediction
          Text(
            String(
              format: "%+.2f kWh versus the median of the previous eight matching weekdays",
              difference)
          )
          .font(.callout.monospacedDigit())
        }
        Text("Energy supplied to the home, excluding energy sent to storage or the grid.")
          .foregroundStyle(Palette.muted)
        HStack(spacing: 24) {
          source("Grid", day.kWh("load-from-grid", .inbound))
          source("Battery", day.kWh("load-from-battery", .inbound))
          source("Solar", day.kWh("load-from-solar", .inbound))
        }
      }.padding(20).frame(maxWidth: .infinity, alignment: .leading).panel()
      ConsumptionTrend(comparison: result, end: day.date, calendar: data.calendar)
      VStack(alignment: .leading, spacing: 16) {
        Text("Historical daily models · before intraday readings").font(.headline)
        Text(
          "Each day uses the preceding eight weeks. Average error covers 28 days ending "
            + day.date.uk("d MMM") + ". Lower is better.")
        Grid(alignment: .leading, horizontalSpacing: 22, verticalSpacing: 12) {
          GridRow {
            Text("Model")
            Text(day.date.uk("d MMM") + " estimate")
            Text("Mean absolute error")
          }.foregroundStyle(Palette.muted)
          ForEach(result.scores, id: \.model) { score in
            GridRow {
              Text(title(score.model))
              Text(String(format: "%.2f kWh", score.lastPrediction))
              Text(String(format: "%.2f kWh/day", score.meanAbsoluteError))
            }
          }
        }.monospacedDigit()
        Text(
          "Historical replay using the latest saved readings, including corrections that may have arrived later."
        )
        .font(.caption).foregroundStyle(Palette.muted)
      }.padding(20).frame(maxWidth: .infinity, alignment: .leading).panel()
    } else {
      ContentUnavailableView(
        "More home energy history needed", systemImage: "chart.line.uptrend.xyaxis",
        description: Text(
          "Insights needs 84 consecutive complete days from one site. Check site history under Devices."
        ))
    }
  }

  private func source(_ name: String, _ kWh: Double?) -> some View {
    VStack(alignment: .leading) {
      Text(name).foregroundStyle(Palette.muted)
      Text(kWh.map { String(format: "%.2f kWh", $0) } ?? "—").font(.headline.monospacedDigit())
    }
  }
}
