import GridLessCore
import SwiftUI

/// Never join different sites or carry an older channel into a newer snapshot.
struct SiteSnapshot {
  let date: Date
  let rows: [Observation]

  init?(_ readings: [Reading]) {
    guard
      let latest = readings.filter(\.isSiteChannel).max(by: {
        $0.observation.startUTC < $1.observation.startUTC
      })
    else { return nil }
    let sample = latest.observation
    date = Date(timeIntervalSince1970: Double(sample.startUTC))
    rows = readings.filter {
      $0.source == latest.source && $0.observation.point.device.id == sample.point.device.id
        && $0.observation.startUTC == sample.startUTC && $0.isSiteChannel
    }.map(\.observation)
  }

  func watts(_ channel: String) -> Double? {
    rows.first { $0.point.channel == channel && $0.quantity.metric == .activePower }?.quantity.value
  }

  var charge: Double? {
    rows.first { $0.quantity.metric == .stateOfCharge }?.quantity.value
  }
}

/// Each arrow describes a measured direction at the site bus, not a source allocation.
struct SiteFlow: View {
  let snapshot: SiteSnapshot
  let details: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      CardHeader(title: "Power flow", icon: "bolt.house.fill", tint: Palette.mint, action: details)
      HStack(spacing: 0) {
        VStack(spacing: 8) {
          branch("Solar", "sun.max.fill", "solar", Palette.amber)
          branch("Grid", "powerplug.fill", "site-grid", Palette.blue)
          branch("Battery", "battery.75percent", "battery", Palette.mint)
        }
        GeometryReader { geo in
          let middle = geo.size.height / 2
          let offset = (geo.size.height + 8) / 3
          Path { path in
            for start in [middle - offset, middle, middle + offset] {
              path.move(to: CGPoint(x: 0, y: start))
              path.addCurve(
                to: CGPoint(x: 22, y: middle),
                control1: CGPoint(x: 20, y: start), control2: CGPoint(x: 2, y: middle))
            }
          }.stroke(Palette.muted.opacity(0.45), lineWidth: 2)
          Circle().fill(Palette.mint).frame(width: 7, height: 7).position(x: 22, y: middle)
        }.frame(width: 24).accessibilityHidden(true)
        VStack(spacing: 6) {
          Image(systemName: "house.fill").font(.title).foregroundStyle(Palette.mint)
            .frame(width: 60, height: 60).background(Palette.mint.opacity(0.12), in: Circle())
            .overlay(Circle().stroke(Palette.mint.opacity(0.35)))
          Text("Home").foregroundStyle(Palette.muted)
          Text(power(snapshot.watts("load"))).font(.headline.monospacedDigit())
            .lineLimit(1).minimumScaleFactor(0.7)
        }.frame(width: 100)
      }
      HStack {
        Text(snapshot.date.uk("d MMM · HH:mm:ss") + " UK")
        Spacer()
        Text("\(snapshot.date, style: .relative) ago")
      }.font(.caption).foregroundStyle(Palette.muted)
    }.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        RadialGradient(
          colors: [Palette.mint.opacity(0.10), .clear],
          center: .trailing, startRadius: 0, endRadius: 300))
  }

  private func power(_ watts: Double?) -> String {
    guard let watts else { return "—" }
    return abs(watts) < 1000
      ? String(format: "%.0f W", abs(watts))
      : String(format: "%.2f kW", abs(watts) / 1000)
  }

  private func branch(_ name: String, _ symbol: String, _ channel: String, _ tint: Color)
    -> some View
  {
    let value = snapshot.watts(channel)
    let active = value.map { $0 != 0 } ?? false
    let supplying = (value ?? 0) > 0
    let charge =
      channel == "battery" ? snapshot.charge.map { String(format: " · %.0f%%", $0) } ?? "" : ""
    return HStack(spacing: 6) {
      Image(systemName: symbol).foregroundStyle(tint).frame(width: 28, height: 28)
        .background(tint.opacity(0.12), in: Circle())
      VStack(alignment: .leading, spacing: 2) {
        Text(name + charge).font(.caption).foregroundStyle(Palette.muted)
        Text(power(value)).font(.headline.monospacedDigit())
      }.lineLimit(1).minimumScaleFactor(0.75).frame(width: 88, alignment: .leading)
      Capsule().fill(active ? tint.opacity(0.55) : Palette.line).frame(height: 2)
        .overlay {
          if active {
            Image(systemName: supplying ? "arrow.right.circle.fill" : "arrow.left.circle.fill")
              .symbolRenderingMode(.palette).foregroundStyle(Palette.base, tint)
              .background(Palette.base, in: Circle())
          }
        }
    }.frame(maxHeight: .infinity)
      .accessibilityElement(children: .combine)
      .accessibilityValue(active ? (supplying ? "Supplying site" : "Receiving from site") : "")
  }
}
