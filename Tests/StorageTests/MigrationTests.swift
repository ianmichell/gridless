import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage
import SQLite3
import Testing

private func execute(_ sql: String, at file: URL) throws {
  var handle: OpaquePointer?
  defer { sqlite3_close(handle) }
  try #require(sqlite3_open(file.path, &handle) == SQLITE_OK)
  try #require(sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK)
}

@Test func upgradingPreservesLegacyIdentityAndPendingFlags() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let id = UUID()
  let key = "v1-octopus-\(id)-gridImport-Wh-0"
  try execute(
    """
    CREATE TABLE readings(
      id TEXT PRIMARY KEY, provider TEXT NOT NULL, source TEXT NOT NULL, flow TEXT NOT NULL,
      startUTC INTEGER NOT NULL, unit TEXT NOT NULL, amount REAL NOT NULL, seconds INTEGER NOT NULL,
      pending INTEGER NOT NULL DEFAULT 1
    ) STRICT;
    INSERT INTO readings VALUES('\(key)','octopus','\(id)','gridImport',0,'Wh',10,1800,1);
    INSERT INTO readings VALUES('hidden','octopus','\(id)','gridImport',1800,'Wh',25,1800,0);
    PRAGMA user_version=1;
    """, at: file)
  let store = try Store(at: file)
  let rows = try await store.pendingReadings()
  #expect(rows.count == 1)
  let first = try #require(rows.first)
  #expect(first.source.id == id)
  #expect(first.source.discriminator == "octopus")
  #expect(first.observation.point.channel == "grid")
  #expect(try await store.measurements().count == 2)
  #expect(first.observation.origin == .measured)
  let corrected = try Observation(
    point: first.observation.point, direction: .inbound, startUTC: 0,
    quantity: .energy(wh: 20, seconds: 1800))
  try await store.commit([Reading(source: first.source, observation: corrected)])
  #expect(try await store.pendingReadings().map(\.observation) == [corrected])
}

@Test func failedCursorWriteRollsBackBatchAfterReopen() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let store = try Store(at: file)
  let source = try Source("org.example", id: UUID())
  let sample = try Observation(
    point: MeasurementPoint(
      device: Device(id: UUID(), category: "inverter"), channel: "generation"),
    direction: .outbound, startUTC: 0, quantity: .power(watts: 100))
  try execute(
    """
    CREATE TRIGGER fail BEFORE INSERT ON checkpoints
    BEGIN SELECT RAISE(ABORT, 'synthetic failure'); END;
    """, at: file)
  await #expect(throws: (any Error).self) {
    try await store.commit(
      [Reading(source: source, observation: sample)],
      checkpoint: Checkpoint(source: source, through: 1))
  }
  let reopened = try Store(at: file)
  #expect(try await reopened.pendingReadings().isEmpty)
  #expect(try await reopened.cursor(for: source) == nil)
}

@Test func rejectsFutureSchemas() throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  try execute("PRAGMA user_version=999;", at: file)
  #expect(throws: StorageError.unsupportedSchema) { try Store(at: file) }
}

@Test func existingCooldownAllowsOneConfirmedLegacy401Retry() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let store = try Store(at: file)
  let source = try Source("demo", id: UUID())
  try execute("INSERT INTO attempts VALUES('demo:\(source.id.uuidString)',1000)", at: file)
  #expect(try await !store.reserveRequest(for: source, at: 100, cooldown: 900))
  #expect(try await store.reserveRequest(for: source, at: 101, cooldown: 900, retryAfter401: true))
  #expect(try await !store.reserveRequest(for: source, at: 102, cooldown: 900, retryAfter401: true))
}
