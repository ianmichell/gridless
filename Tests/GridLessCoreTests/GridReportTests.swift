import Foundation
import GridLessCore
import Testing

@Test(arguments: [("2026-03-29", 46), ("2026-10-25", 50), ("2026-12-23", 48)])
func ukWeekIncludesClockChange(_ day: String, _ expected: Int) throws {
  let anchor = try #require(ISO8601DateFormatter().date(from: day + "T00:00:00Z"))
  let week = try GridWeek(endingOn: Int64(anchor.timeIntervalSince1970))
  #expect(week.days.last?.count == expected * 1800)
  #expect(week.window.count == (288 + expected) * 1800)
}

@Test func backfillTrimsCachedDayAndIsolatesSourcesDirectionsAndChannels() throws {
  let anchor: Int64 = 1_797_984_000
  let week = try GridWeek(endingOn: anchor)
  let meter = Device(id: UUID(), category: "meter")
  let point = try MeasurementPoint(device: meter, channel: "grid")
  let phase = try MeasurementPoint(device: meter, channel: "phase-1")
  let first = try Source("demo", id: UUID())
  let second = try Source("demo", id: UUID())
  func row(_ source: Source, _ channel: MeasurementPoint, _ direction: FlowDirection, _ time: Int64)
    throws -> Reading
  {
    try Reading(
      source: source,
      observation: Observation(
        point: channel, direction: direction, startUTC: time,
        quantity: .energy(wh: 250, seconds: 1800)))
  }
  var rows = try stride(from: anchor, to: anchor + 86400, by: 1800).map {
    try row(first, point, .inbound, $0)
  }
  rows += try [
    row(second, point, .inbound, anchor), row(first, phase, .inbound, anchor),
    row(first, point, .outbound, anchor),
  ]
  let report = try GridReport(
    week: week, readings: rows, source: first, point: point, direction: .inbound)
  #expect(report.samples.count == 48)
  #expect(report.samples.values.reduce(0, +) == 12)
  #expect(report.missingWindow == (anchor - 6 * 86400)..<anchor)
  rows += try stride(from: week.window.lowerBound, to: anchor, by: 1800).map {
    try row(first, point, .inbound, $0)
  }
  let full = try GridReport(
    week: week, readings: rows, source: first, point: point, direction: .inbound)
  #expect(full.missingWindow == nil)
  #expect(full.samples.count == 336)
}

@Test func inspectOnlyUsesAnUnambiguousFullIntervalPrice() throws {
  let start = Date(timeIntervalSince1970: 0)
  let end = start.addingTimeInterval(1800)
  let agreement = try TariffAgreement(code: "A", start: start, end: nil)
  let history = TariffHistory(direction: .inbound, agreements: [agreement])
  let early = try TariffPeriod(code: "A", start: start, end: end, pencePerKWh: 7)
  let late = try TariffPeriod(code: "A", start: end, end: nil, pencePerKWh: 25)
  let wrong = try TariffPeriod(code: "B", start: start, end: nil, pencePerKWh: 99)
  let split = try TariffPeriod(
    code: "A", start: start, end: start.addingTimeInterval(900), pencePerKWh: 8)
  #expect(history.publishedRate(at: 0, prices: [early, late, wrong]) == 7)
  #expect(history.publishedRate(at: 1800, prices: [early, late]) == 25)
  #expect(history.publishedRate(at: 0, prices: [wrong]) == nil)
  #expect(history.publishedRate(at: 0, prices: [split]) == nil)
  #expect(history.publishedRate(at: 0, prices: [early, split]) == nil)
}

@Test(arguments: ["2026-04-05", "2026-11-01", "2026-08-21"])
func previousWeekStopsAtFirstMissingSlotEvenAcrossClockChanges(_ label: String) throws {
  let anchor = try GridWeek.anchor(label)
  let week = try GridWeek(endingOn: anchor)
  let prior = try week.previous()
  #expect(prior.window.upperBound == week.window.lowerBound)
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let source = try Source("demo", id: UUID())
  func next(_ rows: [Reading]) throws -> Range<Int64> {
    try GridReport.nextIncompleteWeek(
      endingOn: anchor, readings: rows, source: source, point: point, direction: .inbound
    ).window
  }
  var rows = try stride(from: prior.window.lowerBound, to: week.window.upperBound, by: 1800).map {
    try Reading(
      source: source,
      observation: Observation(
        point: point, direction: .inbound, startUTC: $0, quantity: .energy(wh: 0, seconds: 1800)))
  }
  #expect(try next(rows).upperBound == prior.window.lowerBound)
  rows.removeFirst()
  #expect(try next(rows) == prior.window)
  rows.removeLast()
  #expect(try next(rows) == week.window)
}
