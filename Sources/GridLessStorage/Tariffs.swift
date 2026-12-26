import Foundation
import GridLessCore

extension Store {
  /// Append an agreement snapshot only when it changes.
  public func saveHistory(_ history: TariffHistory, for source: Source, at now: Int64) throws {
    try saveSnapshot(history, source: source, type: "tariff.history", now: now)
  }

  public func history(for source: Source) throws -> TariffHistory? {
    try snapshot(source: source, type: "tariff.history")
  }

  /// Prices are supplier publications, distinct from actual billing events.
  public func saveRates(_ rates: [TariffPeriod], for source: Source, at now: Int64) throws {
    try saveSnapshot(rates, source: source, type: "tariff.rates", now: now)
  }

  public func rates(for source: Source) throws -> [TariffPeriod] {
    try snapshot(source: source, type: "tariff.rates") ?? []
  }

  private func stream(_ source: Source, _ type: String) -> String {
    [source.discriminator, source.id.uuidString, type].joined(separator: ":")
  }

  func snapshot<T: Decodable>(source: Source, type: String) throws -> T? {
    guard
      let event = try connection.events(
        "WHERE stream=? ORDER BY version DESC LIMIT 1",
        [stream(source, type)]
      ).first
    else { return nil }
    return try JSONDecoder().decode(T.self, from: event.payload)
  }

  func saveSnapshot<T: Codable & Equatable>(
    _ value: T, source: Source, type: String, now: Int64
  ) throws {
    try updateSnapshot(source: source, type: type, now: now) { (_: T?) in value }
  }

  /// Merge under the same SQLite transaction as the append, including across CLI processes.
  func updateSnapshot<T: Codable & Equatable>(
    source: Source, type: String, now: Int64, merge: (T?) -> T
  ) throws {
    let c = connection
    try c.transaction {
      let prior: T? = try snapshot(source: source, type: type)
      let value = merge(prior)
      if prior == value { return }
      try c.append(
        value, id: UUID(), stream: stream(source, type), type: type, effectiveUTC: now,
        correlation: UUID())
    }
  }
}
