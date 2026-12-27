import Foundation
import GridLessCore
import GridLessStorage
import SQLite3
import Testing

@Test func correctionsAreLinkedAndPriorKnowledgeSurvivesReopening() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let store = try Store(at: file)
  let source = try Source("example.charger", id: UUID())
  let device = Device(id: UUID(), category: "charger")
  func sample(_ channel: String, _ wh: Double) throws -> Reading {
    let observation = try Observation(
      point: MeasurementPoint(device: device, channel: channel),
      direction: channel == "ac" ? .inbound : .outbound, startUTC: 0,
      quantity: .energy(wh: wh, seconds: 1800))
    return Reading(source: source, observation: observation)
  }
  let input = try sample("ac", 7200)
  let output = try sample("vehicle", 6700)
  let corrected = try sample("ac", 7100)
  try await store.commit([input, output, input])
  try await store.commit([corrected, corrected])
  let reopened = try Store(at: file)
  let events = try await reopened.events()
  #expect(
    events.map(\.type) == ["measurement.recorded", "measurement.recorded", "measurement.corrected"])
  #expect(events.map(\.version) == [1, 1, 2])
  #expect(events.last?.supersedes == events.first?.id)
  #expect(try await reopened.measurements(through: 2) == [input, output])
  #expect(try await reopened.measurements() == [corrected, output])
  #expect(try await reopened.measurements(in: 0..<1800) == [corrected, output])
  #expect(try await reopened.measurements(in: (-1800)..<0).isEmpty)
  var db: OpaquePointer?
  try #require(sqlite3_open(file.path, &db) == SQLITE_OK)
  defer { sqlite3_close(db) }
  for sql in [
    "UPDATE events SET payload='{}'", "DELETE FROM events",
    "INSERT OR REPLACE INTO events SELECT * FROM events WHERE sequence=1",
  ] {
    #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_CONSTRAINT)
  }
  #expect(try await reopened.events().count == 3)
}

@Test func meterEvidenceDoesNotAutomaticallyPostAndReversalNetsToZero() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let store = try Store(at: file)
  let grid = UUID()
  let home = UUID()
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let observation = try Observation(
    point: point, direction: .inbound, startUTC: 0, quantity: .energy(wh: 250, seconds: 1800))
  let readings = try ["demo.meter", "demo.gateway"].map {
    try Reading(source: Source($0, id: UUID()), observation: observation)
  }
  try await store.commit(readings)
  #expect(try await store.balances().isEmpty)
  let evidence = try await store.events().map(\.id)
  let transfer = try EnergyTransfer(
    from: grid, to: home, milliwattHours: 250000, evidence: evidence)
  let id = UUID()
  try await store.post(transfer, id: id, effectiveUTC: 0)
  try await store.post(transfer, id: id, effectiveUTC: 0)
  try await store.reverse(id)
  try await store.reverse(id)
  #expect(try await store.events().count == 4)
  #expect(try await store.balances(through: 3) == [grid: -250000, home: 250000])
  #expect(try await store.balances() == [grid: 0, home: 0])
}

@Test func manualCooldownSurvivesReopeningAndExpiresAtBoundary() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let first = try Store(at: file)
  let source = try Source("demo", id: UUID())
  #expect(try await first.reserveRequest(for: source, at: 100, cooldown: 900))
  let second = try Store(at: file)
  #expect(try await !second.reserveRequest(for: source, at: 999, cooldown: 900))
  #expect(try await second.reserveRequest(for: source, at: 1000, cooldown: 900))
}

@Test func onlyAnUnauthorizedAttemptPermitsOneManualRetry() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let store = try Store(at: file)
  let source = try Source("demo", id: UUID())
  #expect(try await store.reserveRequest(for: source, at: 100, cooldown: 900))
  #expect(try await !store.reserveRequest(for: source, at: 101, cooldown: 900, retryAfter401: true))
  try await store.markUnauthorized(for: source, deadline: 1000)
  #expect(try await !store.reserveRequest(for: source, at: 102, cooldown: 900))
  #expect(try await store.reserveRequest(for: source, at: 103, cooldown: 900, retryAfter401: true))
  #expect(try await !store.reserveRequest(for: source, at: 104, cooldown: 900, retryAfter401: true))
}

@Test func tariffSnapshotsRemainScopedAndReplayWithoutDuplicates() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let store = try Store(at: file)
  let source = try Source("test", id: UUID())
  let other = try Source("test", id: UUID())
  let start = Date(timeIntervalSince1970: 0)
  let original = try TariffAgreement(code: "TEST", start: start, end: nil)
  let revised = try TariffAgreement(
    code: "TEST", start: start, end: Date(timeIntervalSince1970: 86400))
  let current = TariffHistory(direction: .inbound, agreements: [revised])
  try await store.saveHistory(
    TariffHistory(direction: .inbound, agreements: [original]), for: source, at: 10)
  try await store.saveHistory(current, for: source, at: 20)
  try await store.saveHistory(current, for: source, at: 21)
  let prices = try [TariffPeriod(code: "TEST", start: start, end: nil, pencePerKWh: 7.5)]
  try await store.saveRates(prices, for: source, at: 22)
  let reopened = try Store(at: file)
  #expect(try await reopened.history(for: source) == current)
  #expect(try await reopened.history(for: other) == nil)
  #expect(try await reopened.rates(for: source) == prices)
  #expect(try await reopened.measurements().isEmpty)
  #expect(
    try await reopened.events().map(\.type) == ["tariff.history", "tariff.history", "tariff.rates"])
}
