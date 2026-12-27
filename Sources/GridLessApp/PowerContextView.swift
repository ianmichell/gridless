import SwiftUI

struct PowerContextView: View {
  let rows: [PowerContext]
  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Label("Power and temperature", systemImage: "thermometer.medium").font(.headline)
      Text(
        "Home includes every appliance. Temperatures are from the preceding 15 minutes. A dash means no match."
      )
      .font(.callout).foregroundStyle(Palette.muted)
      if rows.isEmpty {
        Text("Waiting for a home or heat pump power reading.").foregroundStyle(Palette.muted)
      }
      ForEach(rows.prefix(6)) { row in
        Divider()
        HStack(spacing: 18) {
          VStack(alignment: .leading) {
            Text(row.pump ? "Heat pump" : "Home").foregroundStyle(Palette.mint)
            Text(row.stamp.uk("d MMM · HH:mm:ss")).font(.caption)
          }.frame(width: 120, alignment: .leading)
          Text(String(format: "%.3f kW", row.watts / 1000)).font(.headline.monospacedDigit())
          Spacer()
          temperature(row.outside?.estimated == true ? "Outside · model" : "Outside", row.outside)
          if row.zones.isEmpty {
            temperature("Indoor", nil)
          } else {
            ForEach(row.zones.keys.sorted(), id: \.self) { label in
              temperature(label, row.zones[label])
            }
          }
        }
      }
    }.padding(20).panel()
  }

  private func temperature(_ label: String, _ value: PowerContext.Temperature?) -> some View {
    VStack(alignment: .trailing) {
      Text(label).font(.caption).foregroundStyle(Palette.muted)
      Text(value.map { String(format: "%.1f°C", $0.value) } ?? "—").monospacedDigit()
    }.help(value?.stamp.uk("d MMM yyyy · HH:mm:ss") ?? "No recent reading")
  }
}
