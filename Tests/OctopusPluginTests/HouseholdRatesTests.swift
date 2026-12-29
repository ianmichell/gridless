import Foundation
import OctopusPlugin
import Testing

@Test func householdWindowUsesLocalClockAndExcludesVehicleRates() throws {
  let formatter = ISO8601DateFormatter()
  let code = "E-1R-IOG-SMB-EXAMPLE-A"
  let summerStart = try #require(formatter.date(from: "2026-07-01T22:30:00Z"))
  let winterEnd = try #require(formatter.date(from: "2026-01-01T05:30:00Z"))
  #expect(Octopus.possibleBands(code: code, at: summerStart) == [.night])
  #expect(
    Octopus.possibleBands(code: code, at: summerStart.addingTimeInterval(-1)) == [.day, .night])
  #expect(Octopus.possibleBands(code: code, at: winterEnd.addingTimeInterval(-1)) == [.night])
  #expect(Octopus.possibleBands(code: code, at: winterEnd) == [.day, .night])
  #expect(Octopus.possibleBands(code: "OTHER", at: winterEnd) == nil)
}
