import Foundation
import GridLessCore
import GridLessStorage

/// All observed energy in kWh. Missing slots are absent, including dates before a meter started.
struct EnergyTotal: Sendable {
  let kWh: Double?
  let count: Int
  let expected: Int
  let withinHistory: Bool
  var incomplete: Bool { withinHistory && count < expected }

  init(_ values: [Double?], withinHistory: Bool) {
    self.withinHistory = withinHistory
    let observed = values.compactMap { $0 }
    kWh = observed.isEmpty ? nil : observed.reduce(0, +)
    count = observed.count
    expected = values.count
  }

  var coverage: String { "\(count)/\(expected)" }
}

enum Flow: String, CaseIterable, Identifiable {
  case incoming = "Import"
  case outgoing = "Export"
  var id: Self { self }
}

struct EnergyBin: Identifiable, Sendable {
  let id: Date
  let incoming: EnergyTotal
  let outgoing: EnergyTotal
  subscript(_ flow: Flow) -> EnergyTotal { flow == .incoming ? incoming : outgoing }
}

/// Index by absolute time. The UK calendar determines boundaries, including repeated autumn hours.
struct DashboardData: Sendable {
  enum Failure: Error { case missing, unverified, ambiguous }
  let earliest: Date
  let latest: Date
  let heating: [HeatPumpSnapshot]
  let calendar: Calendar
  let tariffs: [MeterTariff]
  let powerContext: [PowerContext]
  let heatPerformance: (day: Date, values: HeatPumpPerformance)?
  let siteDays: [SiteDay]
  let todayInsight: TodayInsight?
  let additional: [Reading]
  let demand: Reading?
  private let spans: [Flow: Range<Int64>]
  private let incoming: [Int64: Double]
  private let outgoing: [Int64: Double]

  static func load(from url: URL) async throws -> Self {
    guard FileManager.default.fileExists(atPath: url.path) else { throw Failure.missing }
    let store = try Store(readOnly: url)
    let all = try await store.measurements()
    let rows = all.filter { row in
      let sample = row.observation
      return sample.point.channel == "grid" && sample.point.device.category == "meter"
        && sample.quantity.metric == .electricalEnergy && sample.quantity.kind == .intervalTotal
        && sample.quantity.seconds == 1800 && sample.origin == .measured
    }
    // A supplier-confirmed direction excludes orphaned test imports. Never sum two meters
    // claiming the same boundary without an explicit source-selection policy.
    var verified = [Reading]()
    var heating = [HeatPumpSnapshot]()
    var tariffs = [MeterTariff]()
    var reports = [HeatPumpSnapshot]()
    var demand: Reading?
    for (source, group) in Dictionary(grouping: rows, by: \.source) {
      try Task.checkCancellation()
      guard let history = try await store.history(for: source), history.direction != .net else {
        continue
      }
      let matched = group.filter { $0.observation.direction == history.direction }
      guard !matched.isEmpty else { continue }
      verified += matched
      var bands = [RateBand: [TariffPeriod]]()
      for band in RateBand.allCases {
        bands[band] = try await store.band(band, for: source)
      }
      tariffs.append(
        MeterTariff(
          provider: source.discriminator,
          flow: history.direction == .inbound ? .incoming : .outgoing, history: history,
          bands: bands))
      if history.direction == .inbound {
        heating = try await store.heating(for: source)
        reports = try await store.recentHeating(for: source)
        demand = all.last { row in
          let observation = row.observation
          return row.source == source && observation.point == matched.first?.observation.point
            && observation.quantity.metric == .activePower
            && observation.quantity.kind == .instantaneous && observation.origin == .measured
            && observation.direction == .net
        }
      }
    }
    return try Self(
      verified: verified, heating: heating, tariffs: tariffs, reports: reports,
      additional: all.filter { $0.observation.point.channel != "grid" }, demand: demand)
  }

  init(
    verified: [Reading], heating: [HeatPumpSnapshot] = [], tariffs: [MeterTariff] = [],
    reports: [HeatPumpSnapshot] = [], additional: [Reading] = [], demand: Reading? = nil
  ) throws {
    guard let zone = TimeZone(identifier: "Europe/London") else { throw DataError.invalidReading }
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = zone
    cal.firstWeekday = 2
    cal.minimumDaysInFirstWeek = 4
    var streams = [Flow: String]()
    var values = [Flow: [Int64: Double]]()
    for row in verified {
      let sample = row.observation
      let flow: Flow = sample.direction == .inbound ? .incoming : .outgoing
      if let stream = streams[flow], stream != row.streamID { throw Failure.ambiguous }
      streams[flow] = row.streamID
      guard sample.startUTC % 1800 == 0, values[flow]?[sample.startUTC] == nil else {
        throw DataError.invalidReading
      }
      values[flow, default: [:]][sample.startUTC] = sample.quantity.value / 1000
    }
    let times = values.values.flatMap(\.keys)
    guard let first = times.min(), let last = times.max() else { throw Failure.unverified }
    spans = values.compactMapValues { readings in
      guard let start = readings.keys.min(), let end = readings.keys.max() else { return nil }
      return start..<(end + 1800)
    }
    incoming = values[.incoming] ?? [:]
    outgoing = values[.outgoing] ?? [:]
    calendar = cal
    self.heating = heating
    powerContext = PowerContext.match(readings: additional, reports: reports)
    let energy = additional.filter {
      $0.observation.point.device.category == "heat-pump"
        && $0.observation.quantity.kind == .intervalTotal && $0.observation.origin == .measured
        && ["electricity-input", "heat-output"].contains($0.observation.point.channel)
    }
    if let stamp = energy.map({ $0.observation.startUTC }).max(),
      let day = cal.dateInterval(of: .day, for: Date(timeIntervalSince1970: Double(stamp))),
      let result = HeatPumpPerformance(
        readings: energy,
        window: Int64(day.start.timeIntervalSince1970)..<Int64(day.end.timeIntervalSince1970))
    {
      heatPerformance = (day.start, result)
    } else {
      heatPerformance = nil
    }
    self.demand = demand
    self.tariffs = tariffs.sorted { $0.flow.rawValue > $1.flow.rawValue }
    siteDays = SiteDay.group(additional.filter(\.isSiteEnergy), calendar: cal)
    todayInsight = TodayInsight(days: siteDays, calendar: cal, now: Date())
    self.additional = Dictionary(
      grouping: additional.filter {
        !$0.isSiteEnergy && $0.observation.point.channel != "outdoor-air"
      }, by: \.streamID
    )
    .compactMap {
      $0.value.max(by: { $0.observation.startUTC < $1.observation.startUTC })
    }.sorted { $0.streamID < $1.streamID }
    latest = cal.startOfDay(for: Date(timeIntervalSince1970: Double(last)))
    earliest = cal.startOfDay(for: Date(timeIntervalSince1970: Double(first)))
  }

  func interval(_ date: Date, period: Period) -> DateInterval {
    calendar.dateInterval(of: period.component, for: date) ?? DateInterval(start: date, duration: 0)
  }

  /// Move by whole civil periods and clamp to the dates actually present.
  func adjacent(_ date: Date, period: Period, step: Int) -> Date? {
    let current = interval(date, period: period)
    guard let candidate = calendar.date(byAdding: period.component, value: step, to: current.start)
    else { return nil }
    let bounds = interval(candidate, period: period)
    guard bounds.end > earliest, bounds.start <= latest else { return nil }
    return min(
      latest,
      max(earliest, calendar.date(byAdding: period.component, value: step, to: date) ?? candidate))
  }

  func total(_ interval: DateInterval) -> EnergyBin {
    let window =
      Int64(interval.start.timeIntervalSince1970)..<Int64(interval.end.timeIntervalSince1970)
    func observed(_ flow: Flow, _ readings: [Int64: Double]) -> EnergyTotal {
      let slots = stride(from: window.lowerBound, to: window.upperBound, by: 1800)
      return EnergyTotal(
        slots.map { readings[$0] }, withinHistory: spans[flow]?.overlaps(window) == true)
    }
    return EnergyBin(
      id: interval.start, incoming: observed(.incoming, incoming),
      outgoing: observed(.outgoing, outgoing))
  }

  func bins(_ date: Date, period scale: Period) -> [EnergyBin] {
    let period = interval(date, period: scale)
    var result = [EnergyBin]()
    var cursor = period.start
    while cursor < period.end {
      let end =
        scale == .day
        ? cursor.addingTimeInterval(1800)
        : interval(cursor, period: scale == .year ? .month : .day).end
      guard end > cursor else { break }
      result.append(total(DateInterval(start: cursor, end: end)))
      cursor = end
    }
    return result
  }
}
