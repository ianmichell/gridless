import Foundation
import GridLessCore
import LoadInsights

/// Aligned, non-overlapping five-minute intervals from one site in kWh.
private struct SiteProfile {
  let home: [Double]
  let grid: [Double]
  let battery: [Double]

  init(day: SiteDay, limit: Int) {
    func series(_ channel: String) -> [Double] {
      let rows = day.samples.filter { $0.point.channel == channel && $0.direction == .inbound }
        .sorted { $0.startUTC < $1.startUTC }
      var result = [Double]()
      for row in rows.prefix(limit) {
        guard row.startUTC == day.id.start + Int64(result.count * 300),
          row.quantity.seconds == 300, row.quantity.value >= 0
        else { break }
        result.append(row.quantity.value / 1000)
      }
      return result
    }
    let direct = series("load-from-grid")
    let solar = series("load-from-solar")
    let stored = series("load-from-battery")
    battery = stored
    home = zip(zip(direct, solar), stored).map { $0.0.0 + $0.0.1 + $0.1 }
    grid = series("site-grid")
  }
}

struct TodayInsight: Sendable {
  let cutoff: Date
  let home: IntradayForecast
  let grid: IntradayForecast?
  let batteryKWh: Double
  let hourlyAverage: [Double]
  let observedHours: [Double]
  let peakHour: Int

  /// Skip clock-change days rather than align different local hours. Require
  /// a recent reading and 56 comparable days in the last nine weeks.
  init?(days: [SiteDay], calendar: Calendar, now: Date) {
    let start = calendar.startOfDay(for: now)
    let current = days.filter { $0.date == start }
    guard current.count == 1, let day = current.first, day.seconds == 86400,
      let lower = calendar.date(byAdding: .day, value: -63, to: start)
    else { return nil }
    let live = SiteProfile(day: day, limit: Int(now.timeIntervalSince(start)) / 300)
    let slots = live.home.count
    guard slots > 0, slots < 288 else { return nil }
    let prior = days.filter {
      $0.date >= lower && $0.date < start && $0.id.source == day.id.source
        && $0.id.device == day.id.device && $0.seconds == 86400
    }.sorted { $0.date < $1.date }

    let complete = prior.map { ($0.date, SiteProfile(day: $0, limit: 288)) }.filter {
      $0.1.home.count == 288
    }
    guard let last = complete.last, last.0.addingTimeInterval(48 * 3600) >= start else {
      return nil
    }
    let profiles = complete.map { $0.1 }
      .suffix(56)
    func forecast(_ key: KeyPath<SiteProfile, [Double]>) -> IntradayForecast? {
      guard live[keyPath: key].count >= slots else { return nil }
      let examples = profiles.compactMap { profile -> IntradayForecast.Example? in
        let values = profile[keyPath: key]
        guard values.count == 288 else { return nil }
        return .init(
          used: values.prefix(slots).reduce(0, +), remaining: values.dropFirst(slots).reduce(0, +))
      }
      return IntradayForecast(
        examples: examples, observed: live[keyPath: key].prefix(slots).reduce(0, +))
    }
    guard let demand = forecast(\.home) else { return nil }
    home = demand
    grid = forecast(\.grid)
    cutoff = start.addingTimeInterval(Double(slots * 300))
    batteryKWh = live.battery.prefix(slots).reduce(0, +)
    func hour(_ index: Int, _ values: [Double]) -> Double {
      values[(12 * index)..<(12 * index + 12)].reduce(0, +)
    }
    let typical = (0..<24).map { index in
      profiles.suffix(28).reduce(0.0) { $0 + hour(index, $1.home) } / 28
    }
    hourlyAverage = typical
    observedHours = (0..<(slots / 12)).map { hour($0, live.home) }
    peakHour = typical.indices.max { typical[$0] < typical[$1] } ?? 0
  }
}
