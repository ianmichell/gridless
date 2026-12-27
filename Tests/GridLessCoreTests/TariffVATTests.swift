import Foundation
import GridLessCore
import Testing

@Test func legacyGrossOnlyPricesRemainDistinctFromPublishedEqualAmounts() throws {
  let legacy = Data(#"{"code":"demo","start":0,"pencePerKWh":12}"#.utf8)
  let prior = try JSONDecoder().decode(TariffPeriod.self, from: legacy)
  #expect(prior.vatPencePerKWh == nil)
  let current = try TariffPeriod(
    code: prior.code, start: prior.start, end: nil, pencePerKWh: 12, excludingVATPencePerKWh: 12)
  #expect(current.vatPencePerKWh == 0)
  #expect(current != prior)
  #expect(
    try JSONDecoder().decode(TariffPeriod.self, from: JSONEncoder().encode(current)) == current)
}
