import Foundation
import GridLessCore
import TeslaPlugin
import Testing

@Test func teslaReadsOnlyTheRequestedEnergySite() async throws {
  let client = try Tesla(
    point: MeasurementPoint(device: Device(id: UUID(), category: "distribution"), channel: "load"),
    site: 42, token: { "fake" },
    fetch: { request in
      #expect(request.httpMethod == "GET")
      #expect(
        request.url?.absoluteString
          == "https://fleet-api.prd.eu.vn.cloud.tesla.com/api/1/energy_sites/42/live_status")
      #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer fake")
      return Data(#"{"response":{"timestamp":"1970-01-01T00:01:00Z","load_power":750}}"#.utf8)
    })
  let rows = try await client.poll()
  #expect(rows.map(\.startUTC) == [60])
  #expect(rows.map(\.quantity) == [.power(watts: 750)])
  #expect(rows.map(\.direction) == [.inbound])
}

@Test func missingCredentialStopsBeforeNetworkAccess() async throws {
  enum Failure: Error { case locked }
  let plugin = try Tesla(
    point: MeasurementPoint(device: Device(id: UUID(), category: "distribution"), channel: "load"),
    site: 42, token: { throw Failure.locked },
    fetch: { _ in
      Issue.record("The transport must not run without a token")
      return Data()
    })
  await #expect(throws: Failure.locked) { try await plugin.poll() }
}
