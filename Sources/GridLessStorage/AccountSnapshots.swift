import Foundation
import GridLessCore

extension Store {
  /// Keep bands independent. An empty publication never overwrites prior knowledge.
  public func saveBand(_ prices: [TariffPeriod], band: RateBand, for source: Source, at now: Int64)
    throws
  {
    guard !prices.isEmpty else { return }
    if band == .standard {
      try saveRates(prices, for: source, at: now)
      return
    }
    try saveSnapshot(prices, source: source, type: "tariff.band." + band.rawValue, now: now)
  }

  public func band(_ band: RateBand, for source: Source) throws -> [TariffPeriod] {
    if band == .standard { return try rates(for: source) }
    return try snapshot(source: source, type: "tariff.band." + band.rawValue) ?? []
  }

  /// Record reports as received without manufacturing a common observation time.
  public func saveHeating(_ statuses: [HeatPumpSnapshot], for source: Source, at now: Int64) throws
  {
    guard !statuses.isEmpty else { return }
    try saveSnapshot(statuses, source: source, type: "heating.status", now: now)
  }

  public func heating(for source: Source) throws -> [HeatPumpSnapshot] {
    try snapshot(source: source, type: "heating.status") ?? []
  }

  /// Retain the individual sensor timestamps when replaying recent status reports.
  public func recentHeating(for source: Source, limit: Int = 256) throws -> [HeatPumpSnapshot] {
    guard (1...1024).contains(limit) else { throw DataError.invalidReading }
    return try connection.events(
      "WHERE stream=? ORDER BY version DESC LIMIT ?",
      [stream(source, "heating.status"), String(limit)]
    )
    .flatMap { try JSONDecoder().decode([HeatPumpSnapshot].self, from: $0.payload) }
  }

  public func sessions(for source: Source) throws -> [FlexEvent] {
    try snapshot(source: source, type: "flex.sessions") ?? []
  }

  /// Retain earlier windows when a later page only covers recent campaigns.
  public func saveSessions(_ incoming: [FlexEvent], for source: Source, at now: Int64) throws {
    guard !incoming.isEmpty else { return }
    try updateSnapshot(source: source, type: "flex.sessions", now: now) { (prior: [FlexEvent]?) in
      var events = prior ?? []
      for item in incoming {
        events.removeAll { $0.code == item.code }
        events.append(item)
      }
      events.sort { ($0.start, $0.code) < ($1.start, $1.code) }
      return events
    }
  }
}
