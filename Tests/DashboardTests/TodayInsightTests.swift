import Foundation
import GridLessCore
import Testing

@testable import GridLessApp

@Test func outlookUsesCommonCompletedBucketsAndKeepsGridSeparate() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
  let start = try #require(ISO8601DateFormatter().date(from: "2026-03-01T00:00:00Z"))
  let source = try Source("fixture", id: UUID())
  let device = Device(id: UUID(), category: "distribution")
  var days = [SiteDay]()
  for offset in -56...0 {
    let stamp = Int64(start.timeIntervalSince1970) + Int64(offset * 86400)
    var samples = [Observation]()
    for (channel, wh) in [
      ("load-from-grid", 100.0), ("load-from-solar", 0),
      ("load-from-battery", 150), ("site-grid", 500),
    ] {
      let point = try MeasurementPoint(device: device, channel: channel)
      for slot in 0..<(offset == 0 ? 15 : 288) {
        if offset == 0 && channel == "load-from-solar" && slot == 12 { continue }
        samples.append(
          try Observation(
            point: point, direction: .inbound,
            startUTC: stamp + Int64(slot * 300), quantity: .energy(wh: wh, seconds: 300)))
      }
    }
    days.append(
      SiteDay(
        id: .init(source: source, device: device.id, start: stamp),
        samples: samples, seconds: 86400))
  }
  let now = start.addingTimeInterval(4500)
  let result = try #require(TodayInsight(days: days, calendar: calendar, now: now))
  #expect(result.cutoff == start.addingTimeInterval(3600))
  #expect(result.observedHours == [3])
  #expect(result.home.total == 72)
  #expect(result.grid?.observed == 6)
  #expect(result.grid?.total == 144)
  #expect(TodayInsight(days: days, calendar: calendar, now: start.addingTimeInterval(299)) == nil)
  #expect(TodayInsight(days: Array(days.dropFirst()), calendar: calendar, now: now) == nil)
}
