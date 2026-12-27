import Foundation

/// A half-open price interval in GBP pence per kilowatt-hour.
public struct TariffPeriod: Codable, Equatable, Sendable {
  public let code: String
  public let start: Date
  public let end: Date?
  /// Published VAT-inclusive price. Never apply VAT again.
  public let pencePerKWh: Decimal
  /// Nil for older snapshots and suppliers that publish only a gross amount.
  public let excludingVATPencePerKWh: Decimal?
  public var vatPencePerKWh: Decimal? { excludingVATPencePerKWh.map { pencePerKWh - $0 } }

  public init(
    code: String, start: Date, end: Date?, pencePerKWh: Decimal,
    excludingVATPencePerKWh: Decimal? = nil
  ) throws {
    guard !code.isEmpty, end.map({ $0 > start }) ?? true, !pencePerKWh.isNaN,
      excludingVATPencePerKWh?.isNaN != true
    else {
      throw DataError.invalidTariff
    }
    self.code = code
    self.start = start
    self.end = end
    self.pencePerKWh = pencePerKWh
    self.excludingVATPencePerKWh = excludingVATPencePerKWh
  }

  public func contains(_ date: Date) -> Bool {
    date >= start && (end.map { date < $0 } ?? true)
  }
}
