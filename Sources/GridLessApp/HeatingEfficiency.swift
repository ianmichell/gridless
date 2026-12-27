import SwiftUI

struct HeatingEfficiency: View {
  let data: DashboardData
  var body: some View {
    if let day = data.heatPerformance {
      VStack(alignment: .leading, spacing: 14) {
        Label("Heat pump efficiency", systemImage: "heat.waves").font(.headline)
        let values = day.values
        Text(
          day.day.uk("d MMM yyyy") + " · "
            + String(
              format: "%.1f of %.1f hours measured together", Double(values.matchedSeconds) / 3600,
              Double(values.requestedSeconds) / 3600)
        ).foregroundStyle(Palette.muted)
        HStack(spacing: 30) {
          value(
            "Electricity in", String(format: "%.3f kWh", values.electricityWh / 1000), Palette.blue)
          value(
            "Heat delivered", String(format: "%.3f kWh", values.deliveredHeatWh / 1000),
            Palette.amber)
          value(
            "COP", values.coefficientOfPerformance.map { String(format: "%.2f", $0) } ?? "—",
            Palette.mint)
        }
      }.frame(maxWidth: .infinity, alignment: .leading).padding(20).panel()
    }
  }

  private func value(_ title: String, _ amount: String, _ tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(title).foregroundStyle(Palette.muted)
      Text(amount).font(.title2.monospacedDigit()).foregroundStyle(tint)
    }
  }
}
