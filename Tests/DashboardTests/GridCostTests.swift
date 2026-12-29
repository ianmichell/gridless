import Foundation
import GridLessCore
import Testing

@testable import GridLessApp

@Test func sampledPowerUsesGrossDirectionalRatesAtPriceBoundary() throws {
  let now = Date(timeIntervalSince1970: 1800)
  let start = Date(timeIntervalSince1970: 0)
  let agreement = try TariffAgreement(code: "TEST", start: start, end: nil)
  func tariff(_ flow: Flow, _ bands: [RateBand: [TariffPeriod]]) -> MeterTariff {
    MeterTariff(
      provider: "test", flow: flow,
      history: TariffHistory(
        direction: flow == .incoming ? .inbound : .outbound, agreements: [agreement]), bands: bands)
  }
  let expired = try TariffPeriod(code: "TEST", start: start, end: now, pencePerKWh: 50)
  let peak = try TariffPeriod(
    code: "TEST", start: now, end: nil, pencePerKWh: 21, excludingVATPencePerKWh: 20)
  let low = try TariffPeriod(code: "TEST", start: now, end: nil, pencePerKWh: 7)
  let buy = GridPower(watts: 2000, date: now, fromMeter: true)
  let sell = GridPower(watts: -500, date: now, fromMeter: false)
  let rates = [
    tariff(.incoming, [.day: [expired, peak], .night: [low]]),
    tariff(.outgoing, [.standard: [low]]),
  ]
  #expect(buy.hourlyPence(using: rates) == 14...42)
  #expect(sell.hourlyPence(using: rates) == Decimal(3.5)...Decimal(3.5))
  #expect(sell.hourlyPence(using: [rates[0]]) == nil)
  #expect(buy.hourlyPence(using: [tariff(.incoming, [.standard: [peak, low]])]) == nil)
  #expect(GridPower(watts: 0, date: now, fromMeter: true).hourlyPence(using: []) == 0...0)
}

@Test func independentSensorSelectionsPreserveDispatcherOrder() {
  #expect(HomeFeeds.Selection.both.feeds == [.power, .heating])
  #expect(HomeFeeds.Selection.power.feeds == [.power])
  #expect(HomeFeeds.Selection.heating.feeds == [.heating])
  #expect(HomeFeeds.Selection.neither.feeds.isEmpty)
}

@Test func todayChargesOnlyContiguousFinishedImportsAtTheApplicableRates() throws {
  let start = Date(timeIntervalSince1970: 0)
  let boundary = start.addingTimeInterval(300)
  let device = Device(id: UUID(), category: "distribution")
  let point = try MeasurementPoint(device: device, channel: "site-grid")
  let id = try SiteDay.Identity(source: Source("site", id: UUID()), device: device.id, start: 0)
  func reading(_ stamp: Int64, _ wh: Double, _ direction: FlowDirection = .inbound) throws
    -> Observation
  {
    try Observation(
      point: point, direction: direction, startUTC: stamp, quantity: .energy(wh: wh, seconds: 300))
  }
  let day = try SiteDay(
    id: id,
    samples: [
      reading(300, 500), reading(0, 1000), reading(0, 3000, .outbound), reading(900, 250),
    ], seconds: 86400)
  let tariff = try MeterTariff(
    provider: "test", flow: .incoming,
    history: TariffHistory(
      direction: .inbound,
      agreements: [TariffAgreement(code: "A", start: start, end: nil)]),
    bands: [
      .standard: [
        TariffPeriod(code: "A", start: start, end: boundary, pencePerKWh: 10),
        TariffPeriod(code: "A", start: boundary, end: nil, pencePerKWh: 30),
      ]
    ])
  let result = try #require(
    DayCost(day: day, now: start.addingTimeInterval(1200), tariffs: [tariff]))
  #expect(result.through == start.addingTimeInterval(600))
  #expect(result.importKWh == 1.5)
  #expect(result.pence == 25...25)
  #expect(
    DayCost(day: day, now: start.addingTimeInterval(599), tariffs: [tariff])?.pence == 10...10)
  #expect(DayCost(day: day, now: boundary, tariffs: [])?.pence == nil)
  #expect(DayCost(day: day, now: start.addingTimeInterval(86400), tariffs: [tariff]) == nil)
}

@Test func overnightPriceUsesOnlyHouseholdBandAndDaytimeAllowsSmartSlots() throws {
  let code = "E-1R-IOG-SMB-EXAMPLE-A"
  let start = try #require(ISO8601DateFormatter().date(from: "2025-12-01T00:00:00Z"))
  func rate(_ pence: Decimal) throws -> TariffPeriod {
    try TariffPeriod(code: code, start: start, end: nil, pencePerKWh: pence)
  }
  let tariff = try MeterTariff(
    provider: "octopus", flow: .incoming,
    history: TariffHistory(
      direction: .inbound,
      agreements: [
        TariffAgreement(code: code, start: start, end: nil)
      ]), bands: [.night: [rate(8)], .day: [rate(32)], .vehiclePeak: [rate(99)]])
  let boundary = start.addingTimeInterval(19800)
  #expect(
    MeterTariff.rates(
      using: [tariff], flow: .incoming, at: boundary.addingTimeInterval(-300), duration: 300)
      == 8...8)
  #expect(
    MeterTariff.rates(using: [tariff], flow: .incoming, at: boundary, duration: 300) == 8...32)
  #expect(
    MeterTariff.rates(
      using: [tariff], flow: .incoming, at: boundary.addingTimeInterval(-60), duration: 300) == nil)
}
