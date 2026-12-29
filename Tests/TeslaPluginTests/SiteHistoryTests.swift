import Foundation
import GridLessCore
import PluginAPI
import TeslaPlugin
import Testing

@Test func dailyEnergyUsesLondonBoundariesAndPreservesWh() async throws {
  let window = try Tesla.day("2025-03-30")
  #expect(window.count == 23 * 3600)
  try #expect(Tesla.day("2025-10-26").count == 25 * 3600)
  let plugin = try Tesla(
    point: MeasurementPoint(device: Device(id: UUID(), category: "distribution"), channel: "load"),
    site: 42, token: { "fixture" },
    fetch: { request in
      let url = try #require(request.url)
      #expect(url.path == "/api/1/energy_sites/42/calendar_history")
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      #expect(query.contains(URLQueryItem(name: "end_date", value: "2025-03-30T22:59:59Z")))
      #expect(query.contains(URLQueryItem(name: "time_zone", value: "Europe/London")))
      return Data(
        #"{"response":{"time_series":[{"timestamp":"2025-03-30T00:00:00+00:00","solar_energy_exported":0,"grid_energy_imported":1500.25,"battery_energy_exported":100,"battery_energy_imported":null}]}}"#
          .utf8)
    })
  let samples = try await plugin.pull(window)
  #expect(samples.map(\.quantity.value) == [0, 1500.25, 100])
  #expect(samples.map(\.direction) == [.outbound, .inbound, .outbound])
  #expect(
    samples.allSatisfy {
      $0.quantity.seconds == 300 && $0.quantity.unit == "Wh" && $0.startUTC == window.lowerBound
    })
}

@Test func siteRejectsWrongDateAndPartialWindows() async throws {
  let window = try Tesla.day("2025-07-01")
  let plugin = try Tesla(
    point: MeasurementPoint(device: Device(id: UUID(), category: "distribution"), channel: "load"),
    site: 42, token: { "fixture" },
    fetch: { _ in
      Data(
        #"{"response":{"time_series":[{"timestamp":"2025-07-02T00:00:00Z","grid_energy_imported":999}]}}"#
          .utf8)
    })
  await #expect(throws: HistoryIssue.self) { try await plugin.pull(window) }
  await #expect(throws: ProviderError.invalidInput) {
    try await plugin.pull(window.lowerBound..<(window.upperBound - 1))
  }
  #expect(throws: ProviderError.invalidInput) {
    try Tesla.day("2025-07-01", now: Date(timeIntervalSince1970: Double(window.upperBound - 1)))
  }
}

@Test func fiveMinuteSiteHistoryKeepsTimestampsAndGaps() async throws {
  let window = try Tesla.day("2025-07-01")
  let plugin = try Tesla(
    point: MeasurementPoint(device: Device(id: UUID(), category: "distribution"), channel: "load"),
    site: 42, token: { "fixture" },
    fetch: { _ in
      Data(
        """
        {"response":{"time_series":[
          {"timestamp":"2025-07-01T00:10:00+01:00","grid_energy_imported":0},
          {"timestamp":"2025-07-01T00:00:00+01:00","grid_energy_imported":17.5}
        ]}}
        """.utf8)
    })
  let rows = try await plugin.pull(window)
  #expect(rows.map(\.startUTC) == [window.lowerBound, window.lowerBound + 600])
  #expect(rows.map(\.quantity) == [.energy(wh: 17.5, seconds: 300), .energy(wh: 0, seconds: 300)])
}

@Test func todayExcludesUnfinishedAndRecentlyClosedBucketsAcrossClockChange() throws {
  let now = try #require(ISO8601DateFormatter().date(from: "2025-10-26T01:13:59Z"))
  let day = try Tesla.day("2025-10-26")
  let window = try Tesla.today(now: now)
  #expect(window.lowerBound == day.lowerBound)
  #expect(window.count == 7500)
  #expect(throws: ProviderError.invalidInput) {
    try Tesla.today(now: Date(timeIntervalSince1970: Double(day.lowerBound + 599)))
  }
}
