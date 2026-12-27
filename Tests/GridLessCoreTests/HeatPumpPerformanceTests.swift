import Foundation
import GridLessCore
import Testing

@Test func heatPumpUsesOnlyPairedIntervalsAndWeightsByInput() throws {
  let source = try Source("fixture", id: UUID())
  let device = Device(id: UUID(), category: "heat-pump")
  func reading(_ start: Int64, _ value: Double, heat: Bool = false, origin: Origin = .measured)
    throws -> Reading
  {
    try Reading(
      source: source,
      observation: Observation(
        point: MeasurementPoint(
          device: device, channel: heat ? "heat-output" : "electricity-input"),
        direction: heat ? .outbound : .inbound, startUTC: start,
        quantity: Quantity(
          heat ? .thermalEnergy : .electricalEnergy, value: value, kind: .intervalTotal,
          seconds: 1800), origin: origin))
  }
  let rows = try [
    reading(0, 100), reading(0, 500, heat: true), reading(1800, 900),
    reading(1800, 1800, heat: true),
    reading(3600, 400), reading(3600, 700, heat: true, origin: .estimated),
    reading(5400, 1000, heat: true),
  ]
  let stats = try #require(HeatPumpPerformance(readings: rows, window: 0..<7200))
  #expect(stats.electricityWh == 1000)
  #expect(stats.deliveredHeatWh == 2300)
  #expect(stats.coefficientOfPerformance == 2.3)
  #expect(stats.matchedSeconds == 3600)
  #expect(stats.requestedSeconds == 7200)
  #expect(HeatPumpPerformance(readings: rows + [rows[0]], window: 0..<7200) == nil)
  let mixed = Reading(source: try Source("other", id: UUID()), observation: rows[1].observation)
  #expect(HeatPumpPerformance(readings: [rows[0], mixed], window: 0..<1800) == nil)
  let overlap = try reading(900, 30)
  #expect(HeatPumpPerformance(readings: rows + [overlap], window: 0..<7200) == nil)
  let idle = try [reading(0, 0), reading(0, 0, heat: true)]
  let zero = try #require(HeatPumpPerformance(readings: idle, window: 0..<1800))
  #expect(zero.coefficientOfPerformance == nil)
  #expect(zero.deliveredHeatWh == 0)
}
