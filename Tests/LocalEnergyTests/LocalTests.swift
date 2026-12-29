import Foundation
import GridLessCore
import Testing

@testable import LocalEnergyPlugin

@Test func idleCarIsStillConnected() throws {
  let vitals = try JSONDecoder().decode(
    WallConnector.Vitals.self,
    from: Data(#"{"vehicle_connected":true,"grid_v":230,"vehicle_current_a":0}"#.utf8))
  #expect(vitals.connected)
  #expect(vitals.estimatedWatts == 0)
  let unplugged = try JSONDecoder().decode(
    WallConnector.Vitals.self,
    from: Data(#"{"vehicle_connected":false,"grid_v":230,"vehicle_current_a":3}"#.utf8))
  #expect(unplugged.estimatedWatts == nil)
}
@Test func localGatewayRetainsSignsAndMissingChannels() throws {
  let rows = try Powerwall.decode(
    Data(
      #"{"site":{"instant_power":-1200},"battery":{"instant_power":-2300},"load":{"instant_power":1500}}"#
        .utf8), charge: Data(#"{"percentage":65}"#.utf8),
    device: Device(id: UUID(), category: "distribution"), time: 100)
  #expect(rows.map(\.quantity.value) == [-1200, 1500, -2300, 65])
  #expect(rows.map(\.point.channel) == ["site-grid", "load", "battery", "battery"])
}
@Test func endpointsRejectExternalOrAmbiguousAddresses() throws {
  _ = try LocalEndpoint(address: "192.168.1.40")
  for address in ["10.1.2.3@example.org", "127.0.0.1", "172.32.0.1", "010.1.2.3", "8.8.8.8"] {
    #expect(throws: (any Error).self) { try LocalEndpoint(address: address) }
  }
}

@Test func credentialsCannotLeakIntoDefaultsOrMoveToANewHost() throws {
  let draft = [
    "address": "10.0.0.1", "fingerprint": String(repeating: "a", count: 64),
    "email": "fixture@example.test", "password": "fixture", "unexpected": "discard",
  ]
  let split = try Powerwall.preferences.split(draft)
  #expect(Set(split.settings.keys) == ["address", "fingerprint"])
  #expect(Set(split.secrets.keys) == ["email", "password"])
  try Powerwall.validate(split.settings, previous: split.settings)
  var moved = split.settings
  moved["address"] = "10.0.0.2"
  #expect(throws: (any Error).self) { try Powerwall.validate(moved, previous: split.settings) }
  #expect(try WallConnector.preferences.split(draft).settings == ["address": "10.0.0.1"])
}
