import Foundation
import GridLessCore
import Testing

@Test func tariffBoundaries() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
  for (month, day, slots) in [(3, 29, 46), (10, 25, 50)] {
    let start = try #require(
      calendar.date(from: DateComponents(year: 2026, month: month, day: day)))
    let end = try #require(calendar.date(byAdding: .day, value: 1, to: start))
    let tariff = try TariffPeriod(code: "test", start: start, end: end, pencePerKWh: -1)
    #expect(tariff.contains(start))
    #expect(!tariff.contains(end))
    #expect(Int(end.timeIntervalSince(start)) / 1800 == slots)
  }
}

@Test func powerAndEnergyRemainDistinctAfterConversion() throws {
  #expect(Quantity.power(kilowatts: 2) == .power(watts: 2000))
  #expect(Quantity.energy(kilowattHours: 1, seconds: 1800) == .energy(wh: 1000, seconds: 1800))
  #expect(Quantity.power(watts: 1000) != .energy(wh: 1000, seconds: 1800))
  #expect(throws: DataError.invalidReading) {
    try Observation(
      point: MeasurementPoint(
        device: Device(id: UUID(), category: "inverter"), channel: "generation"),
      direction: .outbound, startUTC: .max, quantity: .energy(wh: 1, seconds: 1))
  }
}

@Test func registerSnapshotsStaySeparateFromTotalsAndTemperatureHasNoDirection() throws {
  let device = Device(id: UUID(), category: "power-meter")
  let point = try MeasurementPoint(device: device, channel: "phase-1")
  let source = try Source("demo", id: UUID())
  let counter = try Observation(
    point: point, direction: .inbound, startUTC: 0,
    quantity: Quantity(.electricalEnergy, value: 12_500_000, kind: .cumulative))
  let usage = try Observation(
    point: point, direction: .inbound, startUTC: 0,
    quantity: .energy(wh: 500, seconds: 1800))
  #expect(
    Reading(source: source, observation: counter).streamID
      != Reading(source: source, observation: usage).streamID)
  let air = try Observation(point: point, startUTC: 0, quantity: Quantity(.temperature, value: -4))
  #expect(air.quantity.unit == "°C")
  #expect(throws: DataError.invalidReading) {
    try Observation(point: point, direction: .inbound, startUTC: 0, quantity: air.quantity)
  }
  #expect(throws: DataError.invalidReading) {
    try Observation(point: point, startUTC: 0, quantity: Quantity(.stateOfCharge, value: 101))
  }
  #expect(throws: DataError.invalidReading) {
    try Observation(
      point: point, direction: .inbound, startUTC: 0,
      quantity: Quantity(.electricalEnergy, value: 50))
  }
}
