import Foundation
import GridLessCore
import GridLessStorage
import Testing

@testable import GridLessApp

@Test func dashboardReadsCorrectionsAndExcludesOrphans() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  await #expect(throws: DashboardData.Failure.self) { try await DashboardData.load(from: file) }
  #expect(!FileManager.default.fileExists(atPath: file.path))
  let store = try Store(at: file)
  let source = try Source("example", id: UUID())
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let start = try GridWeek.anchor("2024-10-27")
  func row(_ time: Int64, _ wh: Double, _ owner: Source) throws -> Reading {
    try Reading(
      source: owner,
      observation: Observation(
        point: point, direction: .inbound, startUTC: time, quantity: .energy(wh: wh, seconds: 1800))
    )
  }
  try await store.commit([
    row(start, 200, source), row(start + 3600, 0, source),
    row(start, 800, Source("example", id: UUID())),
  ])
  try await store.commit([row(start, 500, source)])
  // A later instantaneous export must not extend or change the metered day.
  let power = try Observation(
    point: point, direction: .net, startUTC: start + 100000, quantity: .power(watts: -850))
  try await store.commit([Reading(source: source, observation: power)])
  let agreement = try TariffAgreement(code: "DEMO", start: Date(timeIntervalSince1970: 0), end: nil)
  try await store.saveHistory(
    TariffHistory(direction: .inbound, agreements: [agreement]), for: source, at: start)
  let data = try await DashboardData.load(from: file)
  #expect(data.demand?.observation == power)
  // Midnight in London still used BST before the clocks changed.
  #expect(data.latest.uk("yyyy-MM-dd HH:mm Z") == "2024-10-27 00:00 +0100")
  #expect(data.total(data.interval(data.latest, period: .day)).incoming.kWh == 0.5)
  let bins = data.bins(data.latest, period: .day)
  try #require(bins.count == 50)
  #expect(bins[2].incoming.kWh == 0.5)
  #expect(bins[3].incoming.kWh == nil)
  #expect(bins[3].incoming.incomplete)
  #expect(!bins[5].incoming.withinHistory)
  #expect(!bins[5].incoming.incomplete)
  #expect(!bins[4].outgoing.withinHistory)
  #expect(bins[4].incoming.kWh == 0)
  #expect(bins[2].id.uk("HH:mm Z") == "01:00 +0100")
  #expect(bins[4].id.uk("HH:mm Z") == "01:00 +0000")
  let total = data.total(data.interval(data.latest, period: .month))
  #expect(total.incoming.kWh == 0.5)
  #expect(total.incoming.expected == 1490)
  #expect(total.outgoing.kWh == nil)
  let readonly = try Store(readOnly: file)
  await #expect(throws: (any Error).self) { try await readonly.commit([row(start, 300, source)]) }
}

@Test func yearWeekAndDayNavigationObserveUKBoundaries() throws {
  let source = try Source("meter", id: UUID())
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let rows = try ["2024-10-01", "2025-03-30", "2025-06-30"].map { day in
    try Reading(
      source: source,
      observation: Observation(
        point: point, direction: .inbound, startUTC: GridWeek.anchor(day),
        quantity: .energy(wh: 250, seconds: 1800)))
  }
  let data = try DashboardData(verified: rows)
  let spring = Date(timeIntervalSince1970: Double(try GridWeek.anchor("2025-03-30")))
  let week = data.bins(spring, period: .week)
  #expect(week.count == 7)
  #expect(week.first?.id.uk("yyyy-MM-dd") == "2025-03-24")
  #expect(week.last?.incoming.expected == 46)
  #expect(data.bins(spring, period: .day).count == 46)
  let months = data.bins(spring, period: .year)
  try #require(months.count == 12)
  #expect(months[2].incoming.kWh == 0.25)
  #expect(months[2].incoming.expected == 1486)
  #expect(months[9].incoming.expected == 1490)
  #expect(data.adjacent(data.latest, period: .year, step: 1) == nil)
  #expect(data.adjacent(data.earliest, period: .month, step: -1) == nil)
  #expect(data.adjacent(spring, period: .year, step: -1) == data.earliest)
}
