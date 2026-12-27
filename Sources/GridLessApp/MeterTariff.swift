import Foundation
import GridLessCore

struct MeterTariff: Identifiable, Sendable {
  let provider: String
  let flow: Flow
  let history: TariffHistory
  let bands: [RateBand: [TariffPeriod]]
  var id: Flow { flow }

  /// No implicit choice between overlapping prices or agreements.
  func published(at date: Date) -> [(RateBand, TariffPeriod)] {
    let agreements = history.agreements.filter {
      $0.start <= date && ($0.end ?? .distantFuture) > date
    }
    guard agreements.count == 1, let code = agreements.first?.code else { return [] }
    return RateBand.allCases.compactMap { band in
      let active = bands[band]?.filter { $0.code == code && $0.contains(date) } ?? []
      guard active.count == 1, let rate = active.first else { return nil }
      return (band, rate)
    }
  }
}

extension RateBand {
  var title: String {
    switch self {
    case .day: "Day"
    case .night: "Night"
    case .vehiclePeak: "EV peak"
    case .vehicleOffPeak: "EV off-peak"
    case .standard: "Standard"
    }
  }
}
