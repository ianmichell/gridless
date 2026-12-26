import CloudKit
import CloudKitAdapter
import Foundation
import GridLessStorage
import Testing

@testable import GridLessCore

@Test func snapshotAndCorrections() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  let db = folder.appendingPathComponent("test.sqlite")
  #expect(throws: (any Error).self) { try Store.backup(from: db, to: folder) }
  let store = try Store(at: db)
  let source = UUID()
  func sample(_ quantity: Quantity) throws -> Reading {
    try Reading(
      source: Source("demo", id: source),
      observation: Observation(
        point: MeasurementPoint(device: Device(id: source, category: "meter"), channel: "grid"),
        direction: .inbound, startUTC: 100, quantity: quantity))
  }
  let first = try sample(.energy(wh: 15, seconds: 1800))
  let correction = try sample(.energy(wh: 16.25, seconds: 1800))
  let watts = try sample(.power(watts: 50))
  try await store.commit([first, first, watts])
  let backup = try Store.backup(from: db, to: folder.appendingPathComponent("copies"))
  try await store.commit([correction])
  let restored = try Store(at: backup)
  let reopened = try Store(at: db)
  #expect(try await restored.pendingReadings() == [watts, first])
  #expect(try await reopened.pendingReadings() == [watts, correction])
  #expect(throws: DataError.self) { try sample(.energy(wh: 2, seconds: 0)) }
  #expect(throws: DataError.self) { try sample(.power(watts: .nan)) }
}

@Test func cloudIdentity() throws {
  let r = try Reading(
    source: Source("demo", id: UUID()),
    observation: Observation(
      point: MeasurementPoint(device: Device(id: UUID(), category: "battery"), channel: "ac"),
      direction: .inbound,
      startUTC: 123, quantity: .power(watts: 500)))
  let record = r.record(in: CKRecordZone.ID(zoneName: "Test"))
  #expect(record.recordID.recordName == r.id)
  #expect(record["unit"] as? String == "W")
}
