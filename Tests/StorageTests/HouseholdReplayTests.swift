import Foundation
import GridLessCore
import GridLessStorage
import Testing

/// Synthetic model exercise. Does not assume availability of any particular provider field.
@Test func mixedHouseholdStreamsRetainBoundariesAndCorrectionsAcrossAutumnClockChange() async throws
{
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let store = try Store(at: file)
  let site = UUID()
  let grid = Device(id: UUID(), category: "meter", siteID: site)
  let pump = Device(id: UUID(), category: "heat-pump", siteID: site)
  let charger = Device(id: UUID(), category: "charger", siteID: site)
  let connections = try ["grid", "gateway", "heat", "wall"].map {
    try Source("demo." + $0, id: UUID())
  }
  let week = try GridWeek(endingOn: GridWeek.anchor("2026-10-25"))
  var rows = [Reading]()
  for instant in stride(from: week.window.lowerBound, to: week.window.upperBound, by: 1800) {
    func record(
      _ source: Source, _ device: Device, _ channel: String, _ direction: FlowDirection?,
      _ quantity: Quantity
    ) throws {
      let point = try MeasurementPoint(device: device, channel: channel)
      let observation = try Observation(
        point: point, direction: direction, startUTC: instant, quantity: quantity)
      rows.append(Reading(source: source, observation: observation))
    }
    try record(connections[0], grid, "grid", .inbound, .energy(wh: 1500, seconds: 1800))
    try record(connections[1], grid, "grid", .inbound, .energy(wh: 1490, seconds: 1800))
    try record(connections[2], pump, "input", .inbound, .energy(wh: 400, seconds: 1800))
    try record(
      connections[2], pump, "output", .outbound,
      Quantity(.thermalEnergy, value: 1200, kind: .intervalTotal, seconds: 1800))
    try record(connections[2], pump, "zone-1", nil, Quantity(.temperature, value: 19.5))
    try record(connections[2], pump, "zone-2", nil, Quantity(.temperature, value: 21))
    try record(connections[2], pump, "zone-1-target", nil, Quantity(.temperature, value: 20))
    try record(connections[3], charger, "supply", .inbound, .energy(wh: 650, seconds: 1800))
  }
  try await store.commit(rows)
  try await store.commit(rows)
  let prior = try await store.events()
  #expect(prior.count == 338 * 8)
  #expect(Set(prior.map(\.stream)).count == 8)
  let old = rows[3]
  let revised = try Observation(
    point: old.observation.point, direction: .outbound, startUTC: old.observation.startUTC,
    quantity: Quantity(.thermalEnergy, value: 1250, kind: .intervalTotal, seconds: 1800))
  try await store.commit([Reading(source: old.source, observation: revised)])
  let reopened = try Store(at: file)
  let latest = try await reopened.measurements()
  #expect(latest.count == 2704)
  #expect(try await reopened.events(after: 2704).first?.supersedes == prior[3].id)
  let gridReport = try GridReport(
    week: week, readings: latest, source: connections[0],
    point: MeasurementPoint(device: grid, channel: "grid"), direction: .inbound)
  #expect(gridReport.samples.values.reduce(0, +) == 507)
  #expect(gridReport.missingWindow == nil)
  let heat = latest.filter { $0.observation.quantity.metric == .thermalEnergy }
  #expect(heat.map(\.observation.quantity.value).reduce(0, +) == 405650)
  #expect(try await reopened.balances().isEmpty)
}
