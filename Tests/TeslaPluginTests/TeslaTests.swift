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

private func siteFixture(_ fields: String, loadOnly: Bool = false) throws -> Tesla {
  try Tesla(
    point: MeasurementPoint(device: Device(id: UUID(), category: "distribution"), channel: "load"),
    site: 42, loadOnly: loadOnly, token: { "fixture" },
    fetch: { _ in
      Data(#"{"response":{"timestamp":"1970-01-01T01:01:00.500+01:00",\#(fields)}}"#.utf8)
    })
}

@Test func siteSnapshotPreservesSignsUnitsAndTimestamp() async throws {
  let fields =
    #""load_power":500,"solar_power":2500,"grid_power":-800,"battery_power":-1200,"percentage_charged":48.5"#
  let rows = try await siteFixture(fields).poll()
  #expect(rows.map(\.point.channel) == ["load", "solar", "site-grid", "battery", "battery"])
  #expect(rows.map(\.quantity.value) == [500, 2500, -800, -1200, 48.5])
  #expect(rows.map(\.quantity.unit) == ["W", "W", "W", "W", "%"])
  #expect(rows.map(\.direction) == [.inbound, .net, .net, .net, nil])
  #expect(rows.allSatisfy { $0.startUTC == 60 })
  let load = try await siteFixture(fields, loadOnly: true).poll()
  #expect(load.map(\.quantity.value) == [500])
}

@Test func siteDoesNotInventMissingChannelsOrAcceptInvalidCharge() async throws {
  let rows = try await siteFixture(#""solar_power":null,"grid_power":0"#).poll()
  #expect(rows.map(\.quantity.value) == [0])
  await #expect(throws: DataError.invalidReading) {
    try await siteFixture(#""load_power":1,"percentage_charged":101"#).poll()
  }
}

@Test func chargerReadUsesOnlySiteEndpointAndRejectsIncompleteTotals() async throws {
  func fixture(_ fields: String) throws -> Tesla {
    try Tesla(
      point: MeasurementPoint(
        device: Device(id: UUID(), category: "distribution"), channel: "load"),
      site: 42, chargerOnly: true, token: { "fixture" },
      fetch: { request in
        #expect(request.url?.path == "/api/1/energy_sites/42/charger_live_status")
        #expect(request.httpMethod == "GET")
        return Data(#"{"response":{\#(fields)}}"#.utf8)
      })
  }
  let sum = try await fixture(
    #""wall_connectors":[{"wall_connector_power":123}],"wall_boxes":[{"charger_power_watts":1100}]"#
  ).poll()
  #expect(sum.map(\.quantity) == [.power(watts: 1223)])
  #expect(sum.first?.origin == .derived)
  await #expect(throws: (any Error).self) {
    try await fixture(#""wall_connectors":[{"wall_connector_power":0},{}]"#).poll()
  }
}

@Test func equipmentReportsModelsWithoutIdentifiers() async throws {
  let site = try Tesla(
    point: MeasurementPoint(device: Device(id: UUID(), category: "distribution"), channel: "load"),
    site: 42, token: { "fixture" },
    fetch: { request in
      #expect(request.url?.path == "/api/1/energy_sites/42/site_info")
      return Data(
        #"{"response":{"site_name":"private","components":{"batteries":[{"part_name":"Powerwall 3","din":"sensitive"}]},"installation_date":"2025-04-03T00:00:00Z"}}"#
          .utf8)
    })
  #expect(try await site.equipment() == ["Battery · Powerwall 3", "Installed · 2025-04-03"])
}
