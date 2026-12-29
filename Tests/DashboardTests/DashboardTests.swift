import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage
import TeslaPlugin
import Testing

@testable import GridLessApp

@Test func dashboardReadsCorrectionsAndExcludesOrphans() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  await #expect(throws: DashboardData.Failure.self) { try await DashboardData.load(from: file) }
  #expect(!FileManager.default.fileExists(atPath: file.path))
  let store = try Store(at: file)
  let source = try Source("example", id: UUID())
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let start = try GridWeek.anchor("2024-10-27")
  func row(_ time: Int64, _ wh: Double, _ owner: Source) throws -> Reading {
    try Reading(
      source: owner,
      observation: Observation(
        point: point, direction: .inbound, startUTC: time, quantity: .energy(wh: wh, seconds: 1800))
    )
  }
  try await store.commit([
    row(start, 200, source), row(start + 3600, 0, source),
    row(start, 800, Source("example", id: UUID())),
  ])
  try await store.commit([row(start, 500, source)])
  // A later instantaneous export must not extend or change the metered day.
  let power = try Observation(
    point: point, direction: .net, startUTC: start + 100000, quantity: .power(watts: -850))
  try await store.commit([Reading(source: source, observation: power)])
  let agreement = try TariffAgreement(code: "DEMO", start: Date(timeIntervalSince1970: 0), end: nil)
  try await store.saveHistory(
    TariffHistory(direction: .inbound, agreements: [agreement]), for: source, at: start)
  let data = try await DashboardData.load(from: file)
  #expect(data.demand?.observation == power)
  // Midnight in London still used BST before the clocks changed.
  #expect(data.latest.uk("yyyy-MM-dd HH:mm Z") == "2024-10-27 00:00 +0100")
  #expect(data.total(data.interval(data.latest, period: .day)).incoming.kWh == 0.5)
  let bins = data.bins(data.latest, period: .day)
  try #require(bins.count == 50)
  #expect(bins[2].incoming.kWh == 0.5)
  #expect(bins[3].incoming.kWh == nil)
  #expect(bins[3].incoming.incomplete)
  #expect(!bins[5].incoming.withinHistory)
  #expect(!bins[5].incoming.incomplete)
  #expect(!bins[4].outgoing.withinHistory)
  #expect(bins[4].incoming.kWh == 0)
  #expect(bins[2].id.uk("HH:mm Z") == "01:00 +0100")
  #expect(bins[4].id.uk("HH:mm Z") == "01:00 +0000")
  let total = data.total(data.interval(data.latest, period: .month))
  #expect(total.incoming.kWh == 0.5)
  #expect(total.incoming.expected == 1490)
  #expect(total.outgoing.kWh == nil)
  let readonly = try Store(readOnly: file)
  await #expect(throws: (any Error).self) { try await readonly.commit([row(start, 300, source)]) }
}

@Test func yearWeekAndDayNavigationObserveUKBoundaries() throws {
  let source = try Source("meter", id: UUID())
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let rows = try ["2024-10-01", "2025-03-30", "2025-06-30"].map { day in
    try Reading(
      source: source,
      observation: Observation(
        point: point, direction: .inbound, startUTC: GridWeek.anchor(day),
        quantity: .energy(wh: 250, seconds: 1800)))
  }
  let data = try DashboardData(verified: rows)
  let spring = Date(timeIntervalSince1970: Double(try GridWeek.anchor("2025-03-30")))
  let week = data.bins(spring, period: .week)
  #expect(week.count == 7)
  #expect(week.first?.id.uk("yyyy-MM-dd") == "2025-03-24")
  #expect(week.last?.incoming.expected == 46)
  #expect(data.bins(spring, period: .day).count == 46)
  let months = data.bins(spring, period: .year)
  try #require(months.count == 12)
  #expect(months[2].incoming.kWh == 0.25)
  #expect(months[2].incoming.expected == 1486)
  #expect(months[9].incoming.expected == 1490)
  #expect(data.adjacent(data.latest, period: .year, step: 1) == nil)
  #expect(data.adjacent(data.earliest, period: .month, step: -1) == nil)
  #expect(data.adjacent(spring, period: .year, step: -1) == data.earliest)
}

@Test func sitePollReplaysWithoutChangingMeterTotals() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let store = try Store(at: file)
  let source = try Source("meter", id: UUID())
  let meter = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let stamp = try GridWeek.anchor("2025-02-03")
  try await store.commit([
    Reading(
      source: source,
      observation: Observation(
        point: meter, direction: .inbound, startUTC: stamp,
        quantity: .energy(wh: 400, seconds: 1800)))
  ])
  let agreement = try TariffAgreement(code: "TEST", start: .distantPast, end: nil)
  try await store.saveHistory(
    TariffHistory(direction: .inbound, agreements: [agreement]), for: source, at: stamp)
  let id = UUID()
  let plugin = try Tesla(
    point: MeasurementPoint(device: Device(id: id, category: "distribution"), channel: "load"),
    site: 42, token: { "fake" },
    fetch: { _ in
      Data(
        #"{"response":{"timestamp":"2025-02-03T00:00:00Z","load_power":1300,"grid_power":800,"battery_power":500,"solar_power":0,"percentage_charged":33}}"#
          .utf8)
    })
  let dispatcher = try Dispatcher(catalog: PluginCatalog([Tesla.self]), sink: store, concurrency: 1)
  let site = try await dispatcher.register(plugin, id: id)
  for _ in 0..<2 { _ = try await dispatcher.pollOnce(site) }
  let data = try await DashboardData.load(from: file)
  #expect(data.siteRows.count == 5)
  #expect(
    data.siteRows.filter { $0.observation.point.channel == "battery" }.map {
      $0.observation.quantity.value
    }.sorted() == [33, 500])
  #expect(data.demand == nil)
  #expect(data.total(data.interval(data.latest, period: .day)).incoming.kWh == 0.4)
}

@Test func dailySiteComparisonKeepsUnitsAndCoverageSeparate() throws {
  let site = try Source("site", id: UUID())
  let device = Device(id: UUID(), category: "distribution")
  let start = try GridWeek.anchor("2025-02-01")
  func reading(_ channel: String, _ offset: Int64, _ wh: Double) throws -> Reading {
    try Reading(
      source: site,
      observation: Observation(
        point: MeasurementPoint(device: device, channel: channel), direction: .inbound,
        startUTC: start + offset,
        quantity: .energy(wh: wh, seconds: 86400)))
  }
  let meter = try Reading(
    source: Source("utility", id: UUID()),
    observation: Observation(
      point: MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid"),
      direction: .inbound, startUTC: start,
      quantity: .energy(wh: 250, seconds: 1800)))
  let data = try DashboardData(
    verified: [meter],
    additional: [
      reading("site-grid", 0, 1550), reading("site-grid", 86400, 0), reading("battery", 0, 0),
    ])
  try #require(data.siteDays.count == 2)
  let day = data.siteDays[1]
  #expect(day.kWh("site-grid", .inbound) == 1.55)
  #expect(day.kWh("battery", .inbound) == 0)
  #expect(day.kWh("battery", .outbound) == nil)
  #expect(data.siteDays[0].kWh("site-grid", .inbound) == 0)
  #expect(data.siteRows.isEmpty)
  #expect(data.additional.isEmpty)
  let partial = data.total(data.interval(data.latest, period: .day)).incoming
  #expect(partial.kWh == 0.25)
  #expect(day.difference(from: partial) == nil)
  let full = EnergyTotal(Array(repeating: 0.03125, count: 48), withinHistory: true)
  let difference = try #require(day.difference(from: full))
  #expect(abs(difference - 0.05) < 0.000001)
}

@Test func weeklyMeterChangeNeedsBothWeeksAndUsesMeanPower() throws {
  let source = try Source("fixture", id: UUID())
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let start = try GridWeek.anchor("2025-02-01")
  let rows = try (0..<672).map { index in
    try Reading(
      source: source,
      observation: Observation(
        point: point, direction: .inbound,
        startUTC: start + Int64(index) * 1800,
        quantity: .energy(wh: index < 336 ? 250 : 500, seconds: 1800)))
  }
  let full = try MeterTrend(data: DashboardData(verified: rows), flow: .incoming)
  #expect(full.changePercent == 100)
  #expect(full.peak?.kW == 1)
  #expect(full.total.kWh == 168)
  let partial = try MeterTrend(
    data: DashboardData(verified: Array(rows.dropFirst())), flow: .incoming)
  #expect(partial.changePercent == nil)
  #expect(partial.previous.count == 335)
}

@Test func siteFiveMinuteTotalsRequireContiguousCoverageAndStayIndependent() throws {
  let source = try Source("site", id: UUID())
  let point = try MeasurementPoint(
    device: Device(id: UUID(), category: "distribution"), channel: "site-grid")
  let start = try GridWeek.anchor("2025-02-01")
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
  let rows = try (0..<288).map { index in
    try Reading(
      source: source,
      observation: Observation(
        point: point, direction: .inbound,
        startUTC: start + Int64(index) * 300, quantity: .energy(wh: 25, seconds: 300)))
  }
  let full = try #require(SiteDay.group(rows, calendar: calendar).first)
  #expect(full.kWh("site-grid", .inbound) == 7.2)
  let supplier = EnergyTotal(Array(repeating: 0.125, count: 48), withinHistory: true)
  let difference = try #require(full.difference(from: supplier))
  #expect(abs(difference - 1.2) < 0.000001)
  let partial = try #require(SiteDay.group(Array(rows.dropLast()), calendar: calendar).first)
  #expect(partial.kWh("site-grid", .inbound) == nil)
  #expect(partial.difference(from: supplier) == nil)
  let overlap = try #require(SiteDay.group(rows + [rows[0]], calendar: calendar).first)
  #expect(overlap.kWh("site-grid", .inbound) == nil)
}

@Test func siteTotalsDoNotDoubleCountOrImputeMissingChannels() throws {
  let source = try Source("site", id: UUID())
  let device = Device(id: UUID(), category: "distribution")
  let identity = SiteDay.Identity(source: source, device: device.id, start: 0)
  func observation(_ name: String, _ wh: Double) throws -> Observation {
    try Observation(
      point: MeasurementPoint(device: device, channel: name), direction: .inbound, startUTC: 0,
      quantity: .energy(wh: wh, seconds: 86400))
  }
  let inputs = try [
    observation("load-from-grid", 900), observation("load-from-battery", 300),
    observation("battery-from-grid", 400), observation("battery-from-solar", 100),
  ]
  let partial = SiteDay(id: identity, samples: inputs, seconds: 86400)
  #expect(partial.householdKWh == nil)
  #expect(partial.chargeKWh == 0.5)
  let full = try SiteDay(
    id: identity,
    samples: inputs + [observation("load-from-solar", 0), observation("battery", 490)],
    seconds: 86400)
  #expect(full.householdKWh == 1.2)
  #expect(full.chargeKWh == 0.49)
  #expect(full.exportKWh == nil)
}

@Test func weekPreservesGapsAndSiteIdentityOverSpringClockChange() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
  let source = try Source("site", id: UUID())
  let device = UUID()
  func entry(_ start: Int64, _ feed: Source, _ id: UUID) -> SiteDay {
    SiteDay(id: .init(source: feed, device: id, start: start), samples: [], seconds: 86400)
  }
  let sunday = try GridWeek.anchor("2024-03-31")
  let end = entry(sunday + 23 * 3600, source, device)
  let days = try [
    end, entry(sunday, source, device), entry(sunday - 86400, source, UUID()),
    entry(sunday - 172800, Source("other", id: source.id), device),
  ]
  let week = end.week(in: days, calendar: calendar)
  #expect(week.count == 7)
  #expect(week.compactMap { $0.day?.id } == [days[1].id, end.id])
  #expect(week.first?.date.timeIntervalSince1970 == Double(sunday - 5 * 86400))
}

@Test func powerFlowDoesNotMixStaleValuesOrDifferentSites() throws {
  let source = try Source("site", id: UUID())
  let device = Device(id: UUID(), category: "distribution")
  func row(_ channel: String, _ watts: Double, _ stamp: Int64, _ feed: Source) throws -> Reading {
    try Reading(
      source: feed,
      observation: Observation(
        point: MeasurementPoint(device: device, channel: channel), direction: .net,
        startUTC: stamp, quantity: .power(watts: watts)))
  }
  let rows = try [
    row("solar", 100, 98, source), row("load", 200, 99, Source("other", id: source.id)),
    row("battery", -750, 100, source), row("site-grid", 0, 100, source),
  ]
  let charger = try row("ev-charging", 7000, 110, source)
  let flow = try #require(SiteSnapshot(rows + [charger]))
  #expect(flow.charger?.quantity.value == 7000)
  #expect(flow.date.timeIntervalSince1970 == 100)
  #expect(flow.watts("solar") == nil)
  #expect(flow.watts("load") == nil)
  #expect(flow.watts("battery") == -750)
  #expect(flow.watts("site-grid") == 0)
  #expect(flow.charge == nil)
}

@Test func flowArrowsRespectWholeWattDisplayPrecision() {
  #expect(PowerPaths.visiblePower(nil) == nil)
  #expect(PowerPaths.visiblePower(-0.009) == nil)
  #expect(PowerPaths.visiblePower(0.49) == nil)
  #expect(PowerPaths.visiblePower(-1.1) == -1.1)
  #expect(PowerPaths.visiblePower(1.1) == 1.1)
}

@Test func gridDisplayUsesNewestMeasuredPowerWithoutChangingSite() throws {
  let device = Device(id: UUID(), category: "distribution")
  func sample(_ channel: String, _ watts: Double, _ time: Int64) throws -> Observation {
    try Observation(
      point: MeasurementPoint(device: device, channel: channel), direction: .net,
      startUTC: time, quantity: .power(watts: watts))
  }
  let site = try #require(
    SiteSnapshot([
      Reading(
        source: Source("site", id: UUID()),
        observation: sample("site-grid", 900, 100))
    ]))
  let now = Date(timeIntervalSince1970: 110)
  for time: Int64 in [99, 100, 111] {
    let meter = try sample("grid", -500, time)
    #expect(site.gridPower(meter: meter, now: now)?.watts == 900)
  }
  for value in [-500.0, 0, 250] {
    let meter = try sample("grid", value, 105)
    let result = try #require(site.gridPower(meter: meter, now: now))
    #expect(result.watts == value)
    #expect(result.fromMeter)
    #expect(result.date.timeIntervalSince1970 == 105)
  }
  #expect(site.watts("site-grid") == 900)
}
