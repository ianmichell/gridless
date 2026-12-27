import Foundation
import GridLessCore
import Testing

@testable import GridLessApp

@Test func powerContextPreservesBoundariesAndOnlyUsesRecentPastTemperatures() throws {
  let source = try Source("fixture", id: UUID())
  let sensor = Device(id: UUID(), category: "weather")
  func outside(_ time: Int64, _ value: Double, _ origin: Origin = .estimated) throws -> Reading {
    try Reading(
      source: source,
      observation: Observation(
        point: MeasurementPoint(device: sensor, channel: "outdoor-air"), startUTC: time,
        quantity: Quantity(.temperature, value: value), origin: origin))
  }
  func power(_ category: String, _ channel: String, _ value: Double) throws -> Reading {
    try Reading(
      source: source,
      observation: Observation(
        point: MeasurementPoint(device: Device(id: UUID(), category: category), channel: channel),
        direction: .inbound, startUTC: 2000, quantity: .power(watts: value)))
  }
  func zone(_ name: String, _ time: TimeInterval) -> HeatPumpSnapshot {
    HeatPumpSnapshot(
      name: name, activity: nil, mode: nil,
      zones: [
        .init(name: nil, celsius: .init(timestamp: Date(timeIntervalSince1970: time), value: 19))
      ], targetCelsius: nil)
  }
  let readings = try [
    power("distribution", "load", 2000), power("heat-pump", "electricity-input", 500),
    power("meter", "grid", 3000), outside(2001, 100), outside(1999, 9, .forecast), outside(1100, 0),
  ]
  let rows = PowerContext.match(
    readings: readings, reports: [zone("Room", 1900), zone("Old", 1099), zone("Future", 2001)])
  #expect(rows.count == 2)
  let pump = try #require(rows.first(where: { $0.pump }))
  #expect(pump.watts == 500)
  #expect(rows.first(where: { !$0.pump })?.watts == 2000)
  #expect(pump.outside?.value == 0)
  #expect(pump.outside?.estimated == true)
  #expect(pump.zones.count == 1)
  #expect(pump.zones["Room"]?.value == 19)
  let measured = try outside(1800, -2, .measured)
  let matched = PowerContext.match(readings: readings + [measured], reports: [])
  #expect(matched.first?.outside?.value == -2)
  #expect(matched.first?.outside?.estimated == false)
}
