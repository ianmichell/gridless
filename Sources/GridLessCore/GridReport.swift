import Foundation

/// A bounded set of UK civil days. UTC keys keep both repeated autumn hours distinct.
public struct GridWeek: Sendable {
  public let days: [Range<Int64>]
  public let window: Range<Int64>

  /// The anchor is the original sample date at UTC midnight.
  public init(endingOn anchor: Int64) throws {
    guard let zone = TimeZone(identifier: "Europe/London"), anchor >= 0, anchor <= 253_402_214_400
    else { throw DataError.invalidReading }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let last = calendar.startOfDay(for: Date(timeIntervalSince1970: Double(anchor)))
    let edges = try (-6...1).map { offset -> Int64 in
      guard let date = calendar.date(byAdding: .day, value: offset, to: last) else {
        throw DataError.invalidReading
      }
      return Int64(date.timeIntervalSince1970)
    }
    days = zip(edges, edges.dropFirst()).map { $0..<$1 }
    window = edges[0]..<edges[7]
  }
}

/// A single meter and direction. Missing intervals remain absent, including on DST days.
public struct GridReport: Sendable {
  public let week: GridWeek
  public let samples: [Int64: Double]

  public init(
    week: GridWeek, readings: [Reading], source: Source, point: MeasurementPoint,
    direction: FlowDirection
  ) throws {
    self.week = week
    var values = [Int64: Double]()
    for row in readings where row.source == source {
      let sample = row.observation
      guard sample.point == point, sample.direction == direction,
        sample.quantity.metric == .electricalEnergy, sample.quantity.kind == .intervalTotal,
        sample.quantity.seconds == 1800, week.window.contains(sample.startUTC)
      else { continue }
      guard sample.startUTC % 1800 == 0, values[sample.startUTC] == nil else {
        throw DataError.invalidReading
      }
      values[sample.startUTC] = sample.quantity.value / 1000
    }
    samples = values
  }

  /// Request only the span between the earliest and latest gaps in a single call.
  public var missingWindow: Range<Int64>? {
    let missing = slots(in: week.window).filter { samples[$0] == nil }
    guard let first = missing.first, let last = missing.last else { return nil }
    return first..<(last + 1800)
  }

  public func slots(in window: Range<Int64>) -> [Int64] {
    Array(stride(from: window.lowerBound, to: window.upperBound, by: 1800))
  }
}
