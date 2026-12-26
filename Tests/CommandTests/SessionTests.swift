import Foundation
import GridLessCore
import GridLessStorage
import Testing

@testable import OctopusCommands

@Test func powerDownAndBookedHourRemainSeparateFromPricesAndUsage() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let source = try Source("example", id: UUID())
  let store = try Store(at: file)
  let power = try OctopusSample.session([
    "a", "powerDown", "2026-01-01T17:00:00Z", "2026-01-01T18:00:00Z", "yes", "1",
  ])
  let args = ["b", "happyHour", "2026-01-03T12:00:00Z", "2026-01-03T13:00:00Z", "yes", "-2"]
  let booked = try OctopusSample.session(args)
  let credited = try OctopusSample.session(args + ["35.75"])
  try await store.saveSessions([booked, power], for: source, at: 1)
  try await store.saveSessions([power, booked], for: source, at: 2)
  #expect(try await store.events().count == 1)
  #expect(booked.creditPence == nil)
  try await store.saveSessions([credited], for: source, at: 3)
  #expect(try await store.sessions(for: source) == [power, credited])
  #expect(try await store.events().count == 2)
  #expect(try await store.measurements().isEmpty)
  #expect(try await store.rates(for: source).isEmpty)
  #expect(throws: SampleError.usage) { try OctopusSample.session(args + ["5p"]) }
}
