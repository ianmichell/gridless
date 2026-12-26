import Foundation

/// Participation, rewards and metered energy are independent facts.
public struct FlexEvent: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable {
    case powerDown, powerUp, happyHour, freeElectricity, other
  }
  public let code: String
  public let kind: Kind
  public let start: Date
  public let end: Date
  public let participating: Bool?
  public let tokens: Int?
  public let creditPence: Decimal?

  public init(
    code: String, kind: Kind, start: Date, end: Date, participating: Bool?, tokens: Int? = nil,
    creditPence: Decimal? = nil
  ) throws {
    guard !code.isEmpty, code.utf8.count <= 128,
      code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_.".contains($0)) }),
      start < end, creditPence?.isNaN != true
    else { throw DataError.invalidReading }
    self.code = code
    self.kind = kind
    self.start = start
    self.end = end
    self.participating = participating
    self.tokens = tokens
    self.creditPence = creditPence
  }
}
