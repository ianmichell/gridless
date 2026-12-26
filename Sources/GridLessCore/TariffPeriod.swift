import Foundation

/// A half-open price interval in GBP pence per kilowatt-hour.
public struct TariffPeriod: Codable, Equatable, Sendable {
  public let code: String
  public let start: Date
  public let end: Date?
  public let pencePerKWh: Decimal

  public init(code: String, start: Date, end: Date?, pencePerKWh: Decimal) throws {
    guard !code.isEmpty, end.map({ $0 > start }) ?? true, !pencePerKWh.isNaN else {
      throw DataError.invalidTariff
    }
    self.code = code
    self.start = start
    self.end = end
    self.pencePerKWh = pencePerKWh
  }

  public func contains(_ date: Date) -> Bool {
    date >= start && (end.map { date < $0 } ?? true)
  }
}
