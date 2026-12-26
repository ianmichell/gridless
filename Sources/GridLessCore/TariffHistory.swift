import Foundation

/// Supplier-confirmed agreement dates, independent of pricing or standing charges.
public struct TariffAgreement: Codable, Equatable, Sendable {
  public let code: String
  public let start: Date
  public let end: Date?

  public init(code: String, start: Date, end: Date?) throws {
    guard !code.isEmpty,
      code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }),
      end.map({ $0 > start }) ?? true
    else { throw DataError.invalidTariff }
    self.code = code
    self.start = start
    self.end = end
  }

  public func covers(_ window: Range<Int64>) -> Bool {
    start.timeIntervalSince1970 <= Double(window.lowerBound)
      && (end.map { $0.timeIntervalSince1970 >= Double(window.upperBound) } ?? true)
  }
}

/// Only persist the selected meter's direction and agreements. No account details.
public struct TariffHistory: Codable, Equatable, Sendable {
  public let direction: FlowDirection
  public let agreements: [TariffAgreement]
  public init(direction: FlowDirection, agreements: [TariffAgreement]) {
    self.direction = direction
    self.agreements = agreements.sorted { $0.start < $1.start }
  }
}

extension TariffHistory {
  /// Quote only when one agreement and one published price cover the entire half hour.
  /// Missing prices, overlapping tariffs and mid-slot changes leave the interval unpriced.
  public func publishedRate(at startUTC: Int64, prices: [TariffPeriod]) -> Decimal? {
    let start = Date(timeIntervalSince1970: Double(startUTC))
    let end = start.addingTimeInterval(1800)
    let active = agreements.filter { $0.start < end && ($0.end ?? .distantFuture) > start }
    guard active.count == 1, let agreement = active.first, agreement.start <= start,
      (agreement.end ?? .distantFuture) >= end
    else { return nil }
    let candidates = prices.filter {
      $0.code == agreement.code && $0.start < end && ($0.end ?? .distantFuture) > start
    }
    guard candidates.count == 1, let price = candidates.first, price.start <= start,
      (price.end ?? .distantFuture) >= end
    else { return nil }
    return price.pencePerKWh
  }
}
