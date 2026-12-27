import SwiftUI

struct ClimateCard: View {
  let rows: [TemperatureRow]
  var open: (() -> Void)? = nil
  @State private var chosen: String?
  var body: some View {
    VStack(spacing: 12) {
      if let open {
        CardHeader(title: "Heating", icon: "thermometer.medium", tint: Palette.amber, action: open)
      } else {
        Text("Heating").font(.headline)
      }
      if let row = rows.first(where: { $0.name == chosen }) ?? rows.first {
        TemperatureDial(row: row)
        HStack(spacing: 6) {
          ForEach(rows.prefix(3)) { value in
            Button {
              chosen = value.name
            } label: {
              VStack(spacing: 5) {
                Text(value.name).font(.caption).lineLimit(1).minimumScaleFactor(0.75)
                Text(value.text).font(.system(size: 15, weight: .semibold, design: .rounded))
              }.frame(maxWidth: .infinity).padding(.vertical, 8)
                .foregroundStyle(row.id == value.id ? Palette.amber : .white)
                .background(
                  row.id == value.id ? Palette.amber.opacity(0.13) : Color.white.opacity(0.045),
                  in: RoundedRectangle(cornerRadius: 11))
            }.buttonStyle(.plain)
          }
        }
        Text(row.stamp?.uk("'Recorded' d MMM yyyy · HH:mm") ?? "Time unavailable").font(.caption)
          .foregroundStyle(Palette.muted)
      } else {
        ContentUnavailableView("No heating reports", systemImage: "thermometer.medium")
      }
    }.padding(20).background(
      RadialGradient(
        colors: [Palette.amber.opacity(0.075), .clear], center: .top, startRadius: 0, endRadius: 320
      ))
  }
}

struct TemperatureDial: View {
  let row: TemperatureRow
  var body: some View {
    let maxValue = max(30, ceil((row.value ?? 0) / 10) * 10 + 10)
    let amount = min(1, max(0, (row.value ?? 0) / maxValue))
    ZStack {
      Circle().trim(from: 0, to: 0.74).stroke(
        Color.white.opacity(0.07), style: StrokeStyle(lineWidth: 9, lineCap: .round))
      Circle().trim(from: 0, to: 0.74 * amount)
        .stroke(
          AngularGradient(
            colors: [Palette.blue, Palette.mint, Palette.amber, Color.orange], center: .center,
            startAngle: .zero, endAngle: .degrees(266)),
          style: StrokeStyle(lineWidth: 9, lineCap: .round)
        )
        .shadow(color: Palette.mint.opacity(0.22), radius: 7)
      ForEach(0...30, id: \.self) { tick in
        Rectangle().fill(.white.opacity(tick % 5 == 0 ? 0.8 : 0.35)).frame(
          width: 1.3, height: tick % 5 == 0 ? 7 : 3
        )
        .frame(maxHeight: .infinity, alignment: .top).padding(12)
        .rotationEffect(.degrees(90 + Double(tick) * 8.88))
      }
    }.rotationEffect(.degrees(137)).aspectRatio(1, contentMode: .fit)
      .overlay {
        VStack(spacing: 5) {
          Text(row.name).font(.callout).foregroundStyle(Palette.muted)
          Text(row.text).font(.system(size: 32, weight: .semibold, design: .rounded))
            .minimumScaleFactor(0.68).lineLimit(1)
          Text(row.target.map { String(format: "Target %.1f°C", $0) } ?? "Temperature · °C").font(
            .caption
          ).foregroundStyle(Palette.muted)
        }.padding(16)
      }.padding(4).frame(maxWidth: .infinity, maxHeight: .infinity)
  }
}
