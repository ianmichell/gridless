import CommandAPI
import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage

extension OctopusSample {
  /// Store timestamped observations without user-assigned zone names.
  func heatingStatus(catalog: PluginCatalog, store: Store, cached: Bool) async throws {
    if cached {
      Self.display(try await store.heating(for: source))
      return
    }
    let dispatcher = try Dispatcher(catalog: catalog, sink: store, concurrency: 1)
    let source = try await connectMeter(scope: .sample, to: dispatcher)
    let snapshots = try await ManualRequest.run(
      for: source, budget: store, cooldown: Self.minimumInterval
    ) {
      try await dispatcher.heatPumpStatus(source, account: "")
    }
    let anonymous = snapshots.map { status in
      HeatPumpSnapshot(
        activity: status.activity, mode: status.mode,
        zones: status.zones.map { .init(name: nil, celsius: $0.celsius) },
        targetCelsius: status.targetCelsius)
    }
    try await store.saveHeating(anonymous, for: source, at: Int64(Date.now.timeIntervalSince1970))
    Self.display(anonymous)
  }

  static func display(_ snapshots: [HeatPumpSnapshot]) {
    if snapshots.isEmpty { print("No heat pump status returned for this account.") }
    for (index, status) in snapshots.enumerated() {
      print("Heating report \(index+1) · last reported values")
      func show<T>(_ label: String, _ report: HeatPumpSnapshot.Report<T>?, unit: String = "") {
        guard let report, let value = report.value else {
          print("\(label) unavailable")
          return
        }
        let stamp = report.timestamp?.ISO8601Format() ?? "timestamp unavailable"
        let text =
          (value as? Double).map { String(format: "%.2f", $0) } ?? String(describing: value)
        print("\(label)  \(text)\(unit)  \(stamp)")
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
