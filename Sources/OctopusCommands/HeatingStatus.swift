import CommandAPI
import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage

extension OctopusSample {
  /// Keep the supplier labels alongside their readings. Array order is not identity.
  func heatingStatus(catalog: PluginCatalog, store: Store, cached: Bool, display: Bool) async throws
  {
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
    try await store.saveHeating(snapshots, for: source, at: Int64(Date.now.timeIntervalSince1970))
    if display { Self.display(snapshots) }
  }

  static func display(_ snapshots: [HeatPumpSnapshot]) {
    if snapshots.isEmpty { print("No heat pump status returned for this account.") }
    func label(_ value: String?, fallback: String) -> String {
      guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
        !value.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
      else { return fallback }
      return value
    }
    print("\(snapshots.count) heating reports · \(snapshots.flatMap(\.zones).count) zone entries")
    for (index, status) in snapshots.enumerated() {
      print(label(status.name, fallback: "Heating report \(index+1)"), "· last reported values")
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
        show(label(zone.name, fallback: "Zone \(i+1)"), zone.celsius, unit: " °C")
      }
    }
  }
}
