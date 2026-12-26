import CommandAPI
import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage

extension OctopusSample {
  /// One explicit probe. Device inventory, zone labels and credentials stay out of the journal.
  func heatingStatus(catalog: PluginCatalog, store: Store) async throws {
    let dispatcher = try Dispatcher(catalog: catalog, sink: store, concurrency: 1)
    let source = try await connectMeter(scope: .sample, to: dispatcher)
    let account = try Terminal.prompt("Octopus account number (A-…, hidden): ")
    let snapshots = try await ManualRequest.run(
      for: source, budget: store, cooldown: Self.minimumInterval
    ) {
      try await dispatcher.heatPumpStatus(source, account: account)
    }
    if snapshots.isEmpty { print("No heat pump status returned for this account.") }
    for (index, status) in snapshots.enumerated() {
      print("Heat pump \(index+1) · last reported values")
      func show<T>(_ label: String, _ report: HeatPumpSnapshot.Report<T>?, unit: String = "") {
        guard let report, let value = report.value else {
          print("\(label) unavailable")
          return
        }
        let stamp = report.timestamp?.ISO8601Format() ?? "timestamp unavailable"
        print("\(label)  \(value)\(unit)  \(stamp)")
      }
      show("Mode", status.mode)
      show("Activity", status.activity)
      show("Target", status.targetCelsius, unit: " °C")
      for (i, zone) in status.zones.enumerated() {
        show("Zone \(i+1)", zone.celsius, unit: " °C")
      }
    }
  }
}
