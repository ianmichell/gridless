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
