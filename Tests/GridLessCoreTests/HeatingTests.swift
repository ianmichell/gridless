import Foundation
import GridLessCore
import Testing

@Test func impossibleTemperaturesAreMissingOnIngestionAndReplay() throws {
  let stamp = Date(timeIntervalSinceReferenceDate: 1)
  let report = HeatPumpSnapshot(
    activity: nil, mode: nil, zones: [], targetCelsius: .init(timestamp: stamp, value: -300))
  #expect(report.targetCelsius?.value == nil)
  #expect(report.targetCelsius?.timestamp == stamp)
  let bytes = Data(
    #"{"zones":[{"celsius":{"value":-2.5}}],"targetCelsius":{"timestamp":1,"value":-300}}"#.utf8)
  let decoded = try JSONDecoder().decode(HeatPumpSnapshot.self, from: bytes)
  #expect(decoded.targetCelsius == report.targetCelsius)
  #expect(decoded.zones.first?.celsius.value == -2.5)
}
