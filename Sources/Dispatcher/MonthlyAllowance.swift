import Foundation
import GridLessCore

/// A local ceiling on site read attempts, not an estimate of a remote invoice.
public struct MonthlyAllowance: Sendable {
  public struct Exhausted: Error { public init() {} }
  public let maximum: Int
  public let used: Int
  public var remaining: Int { max(0, maximum - used) }

  public init(maximum: Int, used: Int) throws {
    guard maximum >= 0, used >= 0 else { throw DataError.invalidReading }
    self.maximum = maximum
    self.used = used
  }

  /// Use UTC so changing the Mac's time zone cannot reset the allowance.
  public static func monthStart(_ instant: Int64) throws -> Int64 {
    var calendar = Calendar(identifier: .gregorian)
    guard let utc = TimeZone(secondsFromGMT: 0) else { throw DataError.invalidReading }
    calendar.timeZone = utc
    guard
      let interval = calendar.dateInterval(
        of: .month, for: Date(timeIntervalSince1970: Double(instant)))
    else { throw DataError.invalidReading }
    return Int64(interval.start.timeIntervalSince1970)
  }
}
