import SwiftUI

extension SiteDay {
  /// Keep empty calendar days visible even across changes to UK summer time.
  func week(in days: [SiteDay], calendar: Calendar) -> [(date: Date, day: SiteDay?)] {
    (-6...0).compactMap { offset in
      guard let date = calendar.date(byAdding: .day, value: offset, to: self.date) else {
        return nil
      }
      let match = days.first {
        $0.id.source == id.source && $0.id.device == id.device && $0.date == date
      }
      return (date, match)
    }
  }
}

/// A common scale across the week for one flow at a time. Flows may overlap.
struct SiteWeek: View {
  let data: DashboardData
  let day: SiteDay
  @State private var flow: Flow = .home

  private enum Flow: String, CaseIterable {
    case home = "Home"
    case solar = "Solar"
    case grid = "Grid import"

    func value(_ day: SiteDay) -> Double? {
      switch self {
      case .home: day.householdKWh
      case .solar: day.kWh("solar", .outbound)
      case .grid: day.kWh("site-grid", .inbound)
      }
    }

    var tint: Color {
      switch self {
      case .home: Palette.mint
      case .solar: Palette.amber
      case .grid: Palette.blue
      }
    }
  }

  var body: some View {
    let points = day.week(in: data.siteDays, calendar: data.calendar).map {
      (date: $0.date, value: $0.day.flatMap(flow.value))
    }
    let values = points.compactMap(\.value)
    let peak = max(values.max() ?? 0, 0.001)
    VStack(alignment: .leading, spacing: 14) {
      HStack {
        Label("Seven days · kWh", systemImage: "chart.bar.fill").font(.headline)
        Spacer()
        Picker("Energy flow", selection: $flow) {
          ForEach(Flow.allCases, id: \.self) { Text($0.rawValue).tag($0) }
        }.labelsHidden().pickerStyle(.segmented).fixedSize()
      }
      HStack(alignment: .bottom, spacing: 8) {
        ForEach(points, id: \.date) { point in
          VStack(spacing: 6) {
            Text(point.value.map { String(format: "%.2f", $0) } ?? "—")
              .font(.callout.monospacedDigit())
            RoundedRectangle(cornerRadius: 4)
              .fill(flow.tint.gradient)
              .frame(width: 26, height: 72 * max(0, point.value ?? 0) / peak)
              .frame(height: 72, alignment: .bottom)
            Text(point.date.uk("d MMM")).font(.caption).foregroundStyle(Palette.muted)
          }
          .frame(maxWidth: .infinity)
          .accessibilityElement(children: .combine)
        }
      }
      if values.count == 7 {
        Text(
          String(
            format: "Week total %.2f kWh  ·  Daily average %.2f kWh", values.reduce(0, +),
            values.reduce(0, +) / 7)
        )
        .font(.callout.monospacedDigit())
      } else {
        Text("\(values.count)/7 complete days · A dash means missing or incomplete readings.")
          .font(.caption).foregroundStyle(Palette.muted)
      }
    }.padding(20).panel()
  }
}
