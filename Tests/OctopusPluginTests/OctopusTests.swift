import Foundation
import OctopusPlugin
import PluginAPI
import Testing

@testable import GridLessCore

@Test func octopusCombinesPagesAndConvertsKilowattHoursToWattHours() async throws {
  let client = try Octopus(
    point: MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid"),
    pageLimit: 2,
    mpan: "0000000000000", serial: "FAKE", apiKey: { "fake" },
    fetch: { request in
      #expect(request.httpMethod == "GET")
      let url = try #require(request.url)
      #expect(url.host == "api.oegb-kraken.energy")
      if url.query == "page=2" {
        return Data(
          """
          {"next":null,"results":[{
            "interval_start":"1970-01-01T00:30:00Z",
            "interval_end":"1970-01-01T01:00:00Z",
            "consumption":0.125
          }]}
          """.utf8)
      }
      let next = url.absoluteString.components(separatedBy: "?")[0] + "?page=2"
      return Data(
        """
        {"next":"\(next)","results":[{
          "interval_start":"1970-01-01T01:00:00+01:00",
          "interval_end":"1970-01-01T00:30:00Z",
          "consumption":0.25
        }]}
        """.utf8)
    })
  let rows = try await client.pull(0..<3600)
  #expect(rows.map(\.startUTC) == [0, 1800])
  #expect(
    rows.map(\.quantity) == [.energy(wh: 250, seconds: 1800), .energy(wh: 125, seconds: 1800)])
}

@Test func octopusRejectsForeignPaginationBeforeSendingCredentials() async throws {
  let client = try Octopus(
    point: MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid"),
    pageLimit: 2,
    mpan: "0000000000000", serial: "FAKE", apiKey: { "fake" },
    fetch: { request in
      #expect(request.url?.host == "api.oegb-kraken.energy")
      return Data(#"{"next":"https://example.org/","results":[]}"#.utf8)
    })
  await #expect(throws: ProviderError.invalidPage) {
    try await client.pull(0..<1800)
  }
}

@Test(arguments: ["0000000000000", "TEST", "fake:", "fake key", ""])
func accidentalPasteFailsBeforeSendingAuthorization(_ paste: String) async throws {
  let client = try Octopus(
    point: MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid"),
    mpan: "0000000000000", serial: "TEST", apiKey: { paste },
    fetch: { _ in
      Issue.record("Unexpected network call")
      return Data()
    })
  await #expect(throws: ProviderError.invalidInput) { try await client.pull(0..<1800) }
}
