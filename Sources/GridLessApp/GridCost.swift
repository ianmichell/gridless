import Foundation
import GridLessCore

extension GridPower {
  /// Pence per hour at the sampled net flow. Never infer a dispatch or a tariff schedule.
  func hourlyPence(using tariffs: [MeterTariff]) -> ClosedRange<Decimal>? {
    guard watts.isFinite else { return nil }
    if watts == 0 { return 0...0 }
    let flow: Flow = watts < 0 ? .outgoing : .incoming
    let matches = tariffs.filter { $0.flow == flow }
    guard matches.count == 1, let meter = matches.first else { return nil }
    let agreements = meter.history.agreements.filter {
      $0.start <= date && date < ($0.end ?? .distantFuture)
    }
    guard agreements.count == 1, let agreement = agreements.first else { return nil }
    var rates = [Decimal]()
    for periods in meter.bands.values {
      let candidates = periods.filter { $0.code == agreement.code && $0.contains(date) }
      guard candidates.count <= 1 else { return nil }
      if let rate = candidates.first { rates.append(rate.pencePerKWh) }
    }
    guard let low = rates.min(), let high = rates.max() else { return nil }
    let power = Decimal(abs(watts)) / 1000
    return (low * power)...(high * power)
  }

  func runningCost(using tariffs: [MeterTariff]) -> String {
    guard let range = hourlyPence(using: tariffs) else { return "Grid cost · rate unavailable" }
    func pounds(_ pence: Decimal) -> String {
      (pence / 100).formatted(.currency(code: "GBP").locale(Locale(identifier: "en_GB")))
    }
    let low = pounds(range.lowerBound)
    let high = pounds(range.upperBound)
    let amount = low == high ? low : low + "–" + high
    return (watts < 0 ? "Est. export earnings" : "Est. grid cost") + " · " + amount + "/h"
  }
}
