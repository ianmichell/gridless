import SwiftUI

enum Palette {
  static let base = Color(red: 0.052, green: 0.079, blue: 0.095)
  static let panel = Color(red: 0.092, green: 0.125, blue: 0.148)
  static let mint = Color(red: 0.39, green: 0.92, blue: 0.77)
  static let blue = Color(red: 0.43, green: 0.77, blue: 1)
  static let amber = Color(red: 1, green: 0.73, blue: 0.42)
  static let muted = Color(red: 0.63, green: 0.70, blue: 0.74)
  static let line = Color.white.opacity(0.085)
}

extension Flow {
  var tint: Color { self == .incoming ? Palette.mint : Palette.amber }
  var symbol: String { self == .incoming ? "arrow.down.left" : "arrow.up.right" }
}

extension View {
  func panel() -> some View {
    background(Palette.panel, in: RoundedRectangle(cornerRadius: 17, style: .continuous))
      .overlay(RoundedRectangle(cornerRadius: 17, style: .continuous).stroke(Palette.line))
  }
  func eyebrow() -> some View {
    font(.system(size: 10, weight: .bold)).tracking(1.3).foregroundStyle(Palette.muted)
  }
}

extension Date {
  /// Avoid converting a UK midnight to the previous day on a Mac in another time zone.
  func uk(_ pattern: String) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.timeZone = TimeZone(identifier: "Europe/London")
    f.dateFormat = pattern
    return f.string(from: self)
  }
}

extension EnergyTotal {
  var amount: String { kWh.map { $0.formatted(.number.precision(.fractionLength(3))) } ?? "—" }
}

struct Brand: View {
  var body: some View {
    HStack(spacing: 10) {
      Image(systemName: "bolt.fill").font(.system(size: 17, weight: .heavy))
        .foregroundStyle(Palette.base).frame(width: 31, height: 31)
        .background(Palette.mint, in: RoundedRectangle(cornerRadius: 10))
      Text("GridLess").font(.system(size: 20, weight: .bold, design: .rounded)).tracking(-0.5)
        .lineLimit(1).minimumScaleFactor(0.85)
    }
  }
}

struct SmallAction: View {
  let symbol: String
  let label: String
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: 13, weight: .semibold))
        .frame(width: 30, height: 30).background(.white.opacity(0.065), in: Circle())
    }.buttonStyle(.plain).help(label).accessibilityLabel(label)
  }
}

struct TemperatureRow: Identifiable {
  let id: Int
  let name: String
  let value: Double?
  let target: Double?
  let stamp: Date?
  var text: String { value.map { String(format: "%.2f°", $0) } ?? "—" }
}

extension DashboardData {
  var temperatures: [TemperatureRow] {
    var rows = [TemperatureRow]()
    for (index, report) in heating.enumerated() {
      for zone in report.zones {
        let title = report.name ?? "Report \(index+1)"
        let suffix = report.zones.count > 1 ? " · \(zone.name ?? "Zone")" : ""
        rows.append(
          TemperatureRow(
            id: rows.count, name: title.capitalized + suffix, value: zone.celsius.value,
            target: report.targetCelsius?.value, stamp: zone.celsius.timestamp))
      }
    }
    return rows
  }
}
