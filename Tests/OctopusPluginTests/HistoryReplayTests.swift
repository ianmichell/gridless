import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage
import OctopusPlugin
import PluginAPI
import Testing

/// Exercise a real dispatcher and journal across simulated CLI restarts. Only HTTP is synthetic.
@Test func interruptedWeekReplaysWithoutDuplicatingReadings() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let id = UUID()
  let point = try MeasurementPoint(device: Device(id: id, category: "meter"), channel: "grid")
  let source = try Source(Octopus.discriminator, id: id)
  let anchor = try GridWeek.anchor("2024-10-27")
  let week = try GridWeek(endingOn: anchor)
  let missing = try GridWeek.anchor("2024-10-27")
  let slots = Array(stride(from: week.window.lowerBound, to: week.window.upperBound, by: 1800))
  #expect(slots.count == 338)

  func fetch(_ times: [Int64], at time: TimeInterval, correct: Bool = false, throttle: Bool = false)
    async throws
  {
    let store = try Store(at: file)
    let dispatcher = try Dispatcher(catalog: PluginCatalog([Octopus.self]), sink: store)
    let plugin = Octopus(
      point: point, scope: .week, mpan: "0000000000000", serial: "TEST", apiKey: { "fake" },
      fetch: { _ in
        if throttle { throw ProviderError.http(429, retryAfter: "60") }
        let rows = times.map { epoch in
          let start = Date(timeIntervalSince1970: Double(epoch))
          let value = correct && epoch == missing ? 0.375 : 0.125
          return """
            {"interval_start":"\(start.ISO8601Format())","interval_end":"\(start.addingTimeInterval(1800).ISO8601Format())","consumption":\(value)}
            """
        }
        return Data("{\"next\":null,\"results\":[\(rows.joined(separator:","))]}".utf8)
      })
    try await dispatcher.register(plugin, id: id)
    try await ManualRequest.run(
      for: source, budget: store, cooldown: 5, clock: { Date(timeIntervalSince1970: time) },
      operation: {
        try await dispatcher.pull(source, window: week.window, resume: false)
      })
  }

  try await fetch(slots.filter { $0 != missing }, at: 100)
  let store = try Store(at: file)
  let incomplete = try GridReport(
    week: week, readings: await store.measurements(), source: source, point: point,
    direction: .inbound)
  #expect(incomplete.missingWindow == missing..<(missing + 1800))
  await #expect(throws: ProviderError.http(429, retryAfter: "60")) {
    try await fetch(slots, at: 105, throttle: true)
  }
  await #expect(throws: ManualRequest.CoolingDown.self) { try await fetch(slots, at: 164) }
  #expect(try await store.events().count == 337)
  try await fetch(slots, at: 165)
  let before = try await store.events()
  #expect(before.count == 338)
  try await fetch(slots, at: 170)
  #expect(try await store.events().map(\.id) == before.map(\.id))
  try await fetch(slots, at: 175, correct: true)
  let events = try await store.events()
  #expect(events.count == 339)
  #expect(events.last?.supersedes == before.last?.id)
  let latest = try await store.measurements()
  #expect(latest.count == 338)
  #expect(latest.reduce(0.0) { $0 + $1.observation.quantity.value } == 42500)
  let next = try GridReport.nextIncompleteWeek(
    endingOn: anchor, readings: latest, source: source, point: point, direction: .inbound)
  #expect(next.window.upperBound == week.window.lowerBound)
}
