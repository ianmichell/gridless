import Foundation
import GridLessCore
import Testing

@Test func localMonthCountsBothClockChangesAndDistinguishesMissingFromZero() throws {
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let source = try Source("fixture", id: UUID())
  func row(_ time: Int64, _ wh: Double, _ flow: FlowDirection = .outbound) throws -> Reading {
    try Reading(
      source: source,
      observation: Observation(
        point: point, direction: flow, startUTC: time, quantity: .energy(wh: wh, seconds: 1800)))
  }
  let boundary = try GridWeek.anchor("2026-04-01") - 3600
  let october = try GridWeek.anchor("2026-10-25")
  let rows = try [
    row(boundary - 1800, 125), row(boundary, 0), row(october, 100), row(october + 3600, 250),
    row(october, 700, .inbound),
  ]
  let months = try GridMonth.observed(
    readings: rows, source: source, point: point, direction: .outbound)
  try #require(months.count == 8)
  #expect(months[0].label == "2026-03")
  #expect(months[0].expected == 1486)
  #expect(months[0].kWh == 0.125)
  #expect(months[1].kWh == 0)
  #expect(months[2].kWh == nil)
  #expect(months[7].expected == 1490)
  #expect(months[7].count == 2)
  #expect(months[7].kWh == 0.35)
}
