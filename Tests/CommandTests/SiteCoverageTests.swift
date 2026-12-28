import CommandAPI
import Foundation
import GridLessCore
import GridLessStorage
import Testing

@testable import TeslaCommands

@Test func siteResumeUsesLocalSlotsAndSkipsCompleteWeekWithoutReserving() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: root) }
  let config = TeslaCommands.Connection(id: UUID(), site: 1)
  try PropertyListEncoder().encode(config).write(to: root.appendingPathComponent("Tesla.plist"))
  let source = try config.source
  let database = root.appendingPathComponent("fixture.sqlite")
  let store = try Store(at: database)
  let label = "2024-10-27"
  let week = try GridWeek(endingOn: GridWeek.anchor(label))
  let day = week.days[6]
  let device = Device(id: source.id, category: "distribution")
  func readings(_ window: Range<Int64>, channel: String = "solar") throws -> [Reading] {
    let point = try MeasurementPoint(device: device, channel: channel)
    return try stride(from: window.lowerBound, to: window.upperBound, by: 300).map {
      Reading(
        source: source,
        observation: try Observation(
          point: point, direction: .outbound,
          startUTC: $0, quantity: .energy(wh: 0, seconds: 300)))
    }
  }
  let rows = try readings(day)
  #expect(rows.count == 300)
  #expect(!SiteCoverage.covers(day, rows: Array(rows.dropLast()) + [rows[0]], source: source))
  let other = try Source("other", id: source.id)
  #expect(!SiteCoverage.covers(day, rows: rows, source: other))
  let battery = try readings(day, channel: "battery")
  try await store.commit(rows + [battery[0]])
  #expect(try await SiteCoverage.nextGap(in: week, source: source, store: store) == day)
  try await store.commit(Array(battery.dropFirst()))
  #expect(try await SiteCoverage.nextGap(in: week, source: source, store: store) == week.days[5])
  for window in week.days.dropLast() { try await store.commit(readings(window)) }
  try await CommandRegistry([TeslaCommands.self]).run(
    ["tesla", "history", label, "--next-missing"], root: root, db: database)
  try await CommandRegistry([TeslaCommands.self]).run(
    ["tesla", "history", label, "--if-missing"], root: root, db: database)
  #expect(try await store.nextAttempt(for: source) == nil)
}
