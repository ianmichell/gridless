import Foundation

extension GridWeek {
  /// The preceding UK week ends on the civil date containing the last instant before this week.
  public func previous() throws -> GridWeek {
    try GridWeek(endingOn: window.lowerBound - 1)
  }

  /// Parse a strict UTC date label. Local day boundaries are resolved by GridWeek.
  public static func anchor(_ label: String) throws -> Int64 {
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withFullDate]
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    guard let day = formatter.date(from: label), formatter.string(from: day) == label else {
      throw DataError.invalidReading
    }
    return Int64(day.timeIntervalSince1970)
  }
}

extension GridReport {
  /// Walk complete weeks only. Group once so the cost stays linear with history length.
  public static func nextIncompleteWeek(
    endingOn anchor: Int64, readings: [Reading], source: Source,
    point: MeasurementPoint, direction: FlowDirection
  ) throws -> GridWeek {
    let rows = readings.filter {
      $0.source == source && $0.observation.point == point && $0.observation.direction == direction
        && $0.observation.quantity.metric == .electricalEnergy
        && $0.observation.quantity.kind == .intervalTotal && $0.observation.quantity.seconds == 1800
    }
    let times = Set(rows.map(\.observation.startUTC))
    var week = try GridWeek(endingOn: anchor)
    while stride(from: week.window.lowerBound, to: week.window.upperBound, by: 1800).allSatisfy(
      times.contains)
    {
      week = try week.previous()
    }
    return week
  }
}
