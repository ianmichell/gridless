import CommandAPI
import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage
import OctopusPlugin

extension OctopusSample {
  /// Only explicit refresh operations use the network.
  func tariffs(catalog: PluginCatalog, store: Store, operation: String?, band: RateBand = .standard)
    async throws
  {
    let source = try source
    let week = try GridWeek(endingOn: dayUTC)
    let now = Int64(Date.now.timeIntervalSince1970)
    if let operation {
      let dispatcher = try Dispatcher(catalog: catalog, sink: store, concurrency: 1)
      let registered = try await connectMeter(scope: .sample, to: dispatcher)
      if operation == "discover" {
        let result = try await ManualRequest.run(
          for: source, budget: store, cooldown: Self.minimumInterval
        ) {
          try await dispatcher.discoverAgreements(registered)
        }
        try await store.saveHistory(result, for: source, at: now)
      } else if operation == "account" {
        let account = try Terminal.prompt("Octopus account number (A-…, hidden): ")
        let result = try await ManualRequest.run(
          for: source, budget: store, cooldown: Self.minimumInterval
        ) {
          try await dispatcher.agreements(registered, account: account)
        }
        try await store.saveHistory(result, for: source, at: now)
      } else {
        guard let history = try await store.history(for: source), history.direction == direction
        else {
          throw SampleError.noTariff
        }
        let matches = history.agreements.filter { $0.covers(week.window) }
        guard matches.count == 1, let agreement = matches.first else { throw SampleError.noTariff }
        let prices = try await ManualRequest.run(
          for: source, budget: store, cooldown: Self.minimumInterval
        ) {
          try await dispatcher.read(registered, using: Octopus.self) { plugin in
            try await plugin.rates(code: agreement.code, window: week.window, band: band)
          }
        }
        guard !prices.isEmpty else {
          print(
            "No published \(band.rawValue) unit prices returned for this week. Cached prices unchanged."
          )
          return
        }
        try await store.saveBand(prices, band: band, for: source, at: now)
      }
    }
    guard let history = try await store.history(for: source) else {
      print("No tariff history cached. Use tariffs account to verify the meter.")
      return
    }
    guard history.direction == direction else { throw SampleError.mismatch }
    print("Verified grid \(label) · agreement dates in UTC")
    for agreement in history.agreements {
      print(
        "\(agreement.start.ISO8601Format()) – \(agreement.end?.ISO8601Format() ?? "open")  \(agreement.code)"
      )
    }
    for band in RateBand.allCases {
      let rates = try await store.band(band, for: source)
      guard !rates.isEmpty else { continue }
      print(
        "Published \(band.rawValue) rates · p/kWh · excludes standing charges and smart overrides"
      )
      for rate in rates {
        let net = rate.excludingVATPencePerKWh.map { String(describing: $0) } ?? "unknown"
        let vat = rate.vatPencePerKWh.map { String(describing: $0) } ?? "unknown"
        print(
          "\(rate.code)  \(rate.start.ISO8601Format()) – \(rate.end?.ISO8601Format() ?? "open")  excl VAT \(net) · VAT \(vat) · incl VAT \(rate.pencePerKWh)"
        )
      }
    }
  }
}
