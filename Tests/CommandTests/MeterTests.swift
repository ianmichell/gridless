import CommandAPI
import Foundation
import GridLessCore
import GridLessStorage
import Testing

@testable import OctopusCommands

@Test func legacyMeterAndNamedExportsRemainIsolated() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: root) }
  let original = try OctopusSample.file(in: root, name: "default")
  let outgoing = try OctopusSample.file(in: root, name: "outgoing")
  let legacyID = UUID()
  let day: Int64 = 1_727_740_800
  let old = try PropertyListSerialization.data(
    fromPropertyList: [
      "id": legacyID.uuidString, "dayUTC": day, "serial": "FAKE", "mpan": "0000000000000",
    ], format: .binary, options: 0)
  try old.write(to: original)
  let config = OctopusSample(
    id: UUID(), mpan: "0000000000001", serial: "FAKE", dayUTC: day, configuredDirection: .outbound)
  let encoder = PropertyListEncoder()
  encoder.outputFormat = .xml
  try encoder.encode(config).write(to: outgoing)
  let names = try OctopusSample.all(in: root).map { $0.0 }
  #expect(Set(names) == ["default", "outgoing"])
  let inbound = try OctopusSample.load(original)
  let outbound = try OctopusSample.load(outgoing)
  #expect(try OctopusSample.select(in: root, alias: nil, target: .export).id == outbound.id)
  #expect(try OctopusSample.select(in: root, alias: nil, target: .import).id == inbound.id)
  await #expect(throws: SampleError.wrongMeter) {
    try await CommandRegistry([OctopusCommands.self]).run(
      ["octopus", "sample", "export", "--meter", "default"], root: root,
      db: root.appendingPathComponent("wrong.sqlite"))
  }
  #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("wrong.sqlite").path))
  #expect(inbound.direction == .inbound)
  #expect(inbound.id == legacyID)
  #expect(outbound.direction == .outbound)
  #expect(throws: SampleError.badAlias) { try OctopusSample.file(in: root, name: "../private") }
  let store = try Store(at: root.appendingPathComponent("test.sqlite"))
  func row(_ meter: OctopusSample, _ value: Double) throws -> Reading {
    try Reading(
      source: meter.source,
      observation: Observation(
        point: meter.point, direction: meter.direction,
        startUTC: day, quantity: .energy(wh: value, seconds: 1800)))
  }
  try await store.commit([row(inbound, 800), row(outbound, 25)])
  #expect(try await inbound.report(store: store).samples[day] == 0.8)
  #expect(try await outbound.report(store: store).samples[day] == 0.025)
  try await store.saveHistory(
    TariffHistory(direction: .outbound, agreements: []), for: inbound.source, at: day)
  await #expect(throws: SampleError.mismatch) {
    try await CommandRegistry([OctopusCommands.self]).run(
      ["octopus", "backfill"], root: root, db: root.appendingPathComponent("test.sqlite"))
  }
  #expect(try await store.nextAttempt(for: inbound.source) == nil)
}

@Test func datedHistorySkipsAnOlderCachedWeekWithoutFillingNewerGaps() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: root) }
  let db = root.appendingPathComponent("test.sqlite")
  let store = try Store(at: db)
  let sample = OctopusSample(
    id: UUID(), mpan: "0000000000000", serial: "FAKE", dayUTC: try GridWeek.anchor("2024-11-03"),
    configuredDirection: .outbound)
  try PropertyListEncoder().encode(sample).write(to: OctopusSample.file(in: root, name: "export"))
  let week = try GridWeek(endingOn: GridWeek.anchor("2024-10-27"))
  let source = try sample.source
  let rows = try stride(from: week.window.lowerBound, to: week.window.upperBound, by: 1800).map {
    instant in
    try Reading(
      source: source,
      observation: Observation(
        point: sample.point, direction: .outbound, startUTC: instant,
        quantity: .energy(wh: 0, seconds: 1800)))
  }
  try await store.commit(rows)
  let registry = try CommandRegistry([OctopusCommands.self])
  let args = ["octopus", "history", "1", "--meter", "export", "--ending-on"]
  try await registry.run(args + ["2024-10-27"], root: root, db: db)
  await #expect(throws: SampleError.usage) {
    try await registry.run(args + ["2999-11-04"], root: root, db: db)
  }
  #expect(try await store.nextAttempt(for: source) == nil)
  #expect(try await store.events().count == 338)
  // The pinned sample is a default, not a ceiling for a later completed week.
  let later = try GridWeek(endingOn: GridWeek.anchor("2024-11-10"))
  let fresh = try stride(from: later.window.lowerBound, to: later.window.upperBound, by: 1800).map {
    instant in
    try Reading(
      source: source,
      observation: Observation(
        point: sample.point, direction: .outbound, startUTC: instant,
        quantity: .energy(wh: 0, seconds: 1800)))
  }
  try await store.commit(fresh)
  try await registry.run(args + ["2024-11-10"], root: root, db: db)
  #expect(try await store.nextAttempt(for: source) == nil)
  #expect(try await store.events().count == 338 + 336)
}

@Test func recentMeterWindowEndsAtLondonMidnightAcrossClockChanges() throws {
  let parser = ISO8601DateFormatter()
  let spring = try OctopusCommands.recentWeek(
    now: #require(parser.date(from: "2025-03-30T23:30:00Z")))
  #expect(spring.window.count == 334 * 1800)
  #expect(
    Date(timeIntervalSince1970: Double(spring.window.upperBound))
      == parser.date(from: "2025-03-30T23:00:00Z"))
  let autumn = try OctopusCommands.recentWeek(
    now: #require(parser.date(from: "2025-10-27T00:00:00Z")))
  #expect(autumn.window.count == 338 * 1800)
  #expect(
    Date(timeIntervalSince1970: Double(autumn.window.upperBound))
      == parser.date(from: "2025-10-27T00:00:00Z"))
}
