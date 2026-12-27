import Foundation

/// Two adjacent UK calendar weeks ending on the latest meter day.
/// Compare observed energy only with full coverage. Peak power is a half-hour mean.
struct MeterTrend {
  let days: [EnergyBin]
  let total: EnergyTotal
  let previous: EnergyTotal
  let peak: (start: Date, kW: Double)?

  var changePercent: Double? {
    guard total.count == total.expected, previous.count == previous.expected,
      let current = total.kWh, let prior = previous.kWh, prior > 0
    else { return nil }
    return (current - prior) / prior * 100
  }

  init(data: DashboardData, flow: Flow) {
    let recent = data.recentDays
    days = recent
    let end = data.interval(data.latest, period: .day).end
    let start = recent.first?.id ?? data.latest
    let before = data.calendar.date(byAdding: .day, value: -7, to: start) ?? start
    total = data.total(DateInterval(start: start, end: end))[flow]
    previous = data.total(DateInterval(start: before, end: start))[flow]
    var highest: (start: Date, kW: Double)?
    for day in recent {
      for slot in data.bins(day.id, period: .day) {
        guard let kWh = slot[flow].kWh, kWh > 0 else { continue }
        if kWh * 2 > (highest?.kW ?? 0) { highest = (slot.id, kWh * 2) }
      }
    }
    peak = highest
  }
}
