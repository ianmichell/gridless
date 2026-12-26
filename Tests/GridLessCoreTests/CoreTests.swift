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
    try Observation(flow: .solar, startUTC: .max, quantity: .energy(wh: 1, seconds: 1))
  }
}
