import Foundation
import GridLessCore
import PluginAPI

extension MeterTariff {
  /// Require unbroken coverage for the entire interval, including price changes.
  static func rates(using tariffs: [MeterTariff], flow: Flow, at date: Date, duration: TimeInterval)
    -> ClosedRange<Decimal>?
  {
    let matches = tariffs.filter { $0.flow == flow }
    guard matches.count == 1, let meter = matches.first else { return nil }
    let end = date.addingTimeInterval(duration)
    func overlaps(_ start: Date, _ until: Date?) -> Bool {
      (start <= date || start < end) && date < (until ?? .distantFuture)
    }
    let agreements = meter.history.agreements.filter { overlaps($0.start, $0.end) }
    guard agreements.count == 1, let agreement = agreements.first, agreement.start <= date,
      (agreement.end ?? .distantFuture) >= end
    else { return nil }
    var rates = [Decimal]()
    let policy = HomeFeeds.householdRates(for: meter.provider)
    let allowed = policy?.possibleBands(code: agreement.code, at: date)
    if duration > 0, let allowed,
      policy?.possibleBands(code: agreement.code, at: end.addingTimeInterval(-1)) != allowed
    {
      return nil
    }
    for (band, periods) in meter.bands {
      if let allowed, !allowed.contains(band) { continue }
      let candidates = periods.filter { $0.code == agreement.code && overlaps($0.start, $0.end) }
      guard candidates.count <= 1 else { return nil }
      if let rate = candidates.first {
        guard rate.start <= date, (rate.end ?? .distantFuture) >= end else { return nil }
        rates.append(rate.pencePerKWh)
      }
    }
    if let allowed, rates.count != allowed.count { return nil }
    guard let low = rates.min(), let high = rates.max() else { return nil }
    return low...high
  }
}

extension ClosedRange where Bound == Decimal {
  var pounds: String {
    func format(_ pence: Decimal) -> String {
      (pence / 100).formatted(.currency(code: "GBP").locale(Locale(identifier: "en_GB")))
    }
    let low = format(lowerBound)
    let high = format(upperBound)
    return low == high ? low : low + "–" + high
  }
}

extension GridPower {
  /// Pence per hour at the sampled net flow. Never infer a dispatch or a tariff schedule.
  func hourlyPence(using tariffs: [MeterTariff]) -> ClosedRange<Decimal>? {
    guard watts.isFinite else { return nil }
    if watts == 0 { return 0...0 }
    guard
      let rates = MeterTariff.rates(
        using: tariffs, flow: watts < 0 ? .outgoing : .incoming, at: date, duration: 0)
    else { return nil }
    let power = Decimal(abs(watts)) / 1000
    return (rates.lowerBound * power)...(rates.upperBound * power)
  }

  func runningCost(using tariffs: [MeterTariff]) -> String {
    guard let range = hourlyPence(using: tariffs) else { return "Grid cost · rate unavailable" }
    return (watts < 0 ? "Est. export earnings" : "Est. grid cost") + " · " + range.pounds + "/h"
  }
}
