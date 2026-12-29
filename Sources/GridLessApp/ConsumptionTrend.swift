import Charts
import LoadInsights
import SwiftUI

/// Compare equal spans with matching weekdays, even when the UK clocks change.
struct ConsumptionTrend: View {
  let comparison: Comparison
  let end: Date
  let calendar: Calendar
  @State private var selected: Int?

  private func date(_ index: Int) -> String {
    calendar.date(byAdding: .day, value: index - 27, to: end)?.uk("d MMM") ?? ""
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text("Daily home use · " + date(0) + " – " + date(27)).font(.headline)
        Spacer()
        if let change = comparison.percentChange {
          Text(String(format: "%+.1f%%", change)).font(.headline.monospacedDigit())
        }
      }
      HStack(spacing: 22) {
        Label(
          String(format: "Last four weeks · %.2f kWh/day", comparison.recentMean),
          systemImage: "circle.fill"
        ).foregroundStyle(Palette.mint)
        Label(
          String(format: "Previous four · %.2f kWh/day", comparison.previousMean),
          systemImage: "minus"
        ).foregroundStyle(Palette.muted)
      }.font(.callout.monospacedDigit())
      Chart {
        ForEach(comparison.recent.indices, id: \.self) { index in
          BarMark(x: .value("Day", index), y: .value("Home kWh", comparison.recent[index]))
            .foregroundStyle(
              Palette.mint.opacity(selected == nil || selected == index ? 0.85 : 0.38)
            )
            .cornerRadius(3)
          LineMark(
            x: .value("Day", index), y: .value("Four weeks earlier", comparison.previous[index])
          )
          .foregroundStyle(.white.opacity(0.8))
          .lineStyle(StrokeStyle(lineWidth: 1.7, dash: [5, 4]))
        }
      }
      .chartXScale(domain: -1...28)
      .chartXAxis {
        AxisMarks(values: [0, 7, 14, 21, 27]) { value in
          if let index = value.as(Int.self) {
            AxisValueLabel { Text(date(index)) }
          }
        }
      }
      .chartYAxisLabel("kWh")
      .chartXSelection(value: $selected)
      .frame(height: 150)
      if let selected, comparison.recent.indices.contains(selected) {
        Text(
          date(selected) + String(format: " · %.2f kWh     ", comparison.recent[selected])
            + date(selected - 28) + String(format: " · %.2f kWh", comparison.previous[selected])
        )
        .font(.caption.monospacedDigit())
      } else {
        Text("Select a day to compare it with the same weekday four weeks earlier.")
          .font(.caption).foregroundStyle(Palette.muted)
      }
    }.padding(20).panel()
  }
}
