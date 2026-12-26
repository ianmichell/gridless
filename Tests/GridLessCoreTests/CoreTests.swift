import CloudKit
import Foundation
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
      provider: .octopus, source: source, flow: .gridImport, startUTC: 100, quantity: quantity)
  }
  let first = try sample(.energy(wh: 15, seconds: 1800))
  let correction = try sample(.energy(wh: 16.25, seconds: 1800))
  let watts = try sample(.power(watts: 50))
  try await store.save([first, first, watts])
  let backup = try Store.backup(from: db, to: folder.appendingPathComponent("copies"))
  try await store.save([correction])
  let restored = try Store(at: backup)
  let reopened = try Store(at: db)
  #expect(try await restored.pendingReadings() == [watts, first])
  #expect(try await reopened.pendingReadings() == [watts, correction])
  #expect(throws: DataError.self) { try sample(.energy(wh: 2, seconds: 0)) }
  #expect(throws: DataError.self) { try sample(.power(watts: .nan)) }
}

@Test func cloudIdentity() throws {
  let r = try Reading(
    provider: .tesla, source: UUID(), flow: .batteryCharge,
    startUTC: 123, quantity: .power(watts: 500))
  let record = r.record(in: CKRecordZone.ID(zoneName: "Test"))
  #expect(record.recordID.recordName == r.id)
  #expect(record["unit"] as? String == "W")
}

@Test func tariffBoundaries() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
  for (month, day, slots) in [(3, 29, 46), (10, 25, 50)] {
    let start = try #require(
      calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
    let end = try #require(calendar.date(byAdding: .day, value: 1, to: start))
    let tariff = try TariffPeriod(code: "test", start: start, end: end, pencePerKWh: -1)
    #expect(tariff.contains(start))
    #expect(!tariff.contains(end))
    #expect(Int(end.timeIntervalSince(start)) / 1800 == slots)
  }
}
