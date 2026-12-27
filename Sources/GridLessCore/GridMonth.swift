import Foundation

/// A calendar-month projection of one half-hourly grid stream. No synthetic zeros.
public struct GridMonth: Sendable {
  public let label: String
  public let count: Int
  public let expected: Int
  public let kWh: Double?

  /// Include empty months between observations. Clock changes alter the expected count.
  public static func observed(
    readings: [Reading], source: Source, point: MeasurementPoint,
    direction: FlowDirection
  ) throws -> [Self] {
    guard let zone = TimeZone(identifier: "Europe/London") else { throw DataError.invalidReading }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    var slots = [Int64: Double]()
    for row in readings where row.source == source {
      let sample = row.observation
      guard sample.point == point, sample.direction == direction,
        sample.quantity.kind == .intervalTotal, sample.quantity.metric == .electricalEnergy,
        sample.quantity.seconds == 1800
      else { continue }
      guard sample.startUTC % 1800 == 0, slots[sample.startUTC] == nil else {
        throw DataError.invalidReading
      }
      slots[sample.startUTC] = sample.quantity.value
    }
    let times = slots.keys.sorted()
    guard let first = times.first else { return [] }
    var start = Date(timeIntervalSince1970: Double(first))
    var index = 0
    var months = [Self]()
    while index < times.count {
      guard let month = calendar.dateInterval(of: .month, for: start), month.end > start else {
        throw DataError.invalidReading
      }
      let label = String(
        format: "%04d-%02d", calendar.component(.year, from: start),
        calendar.component(.month, from: start))
      let before = index
      var wh = 0.0
      while index < times.count, Double(times[index]) < month.end.timeIntervalSince1970 {
        wh += slots[times[index], default: 0]
        index += 1
      }
      months.append(
        Self(
          label: label, count: index - before, expected: Int(month.duration) / 1800,
          kWh: index == before ? nil : wh / 1000))
      start = month.end
    }
    return months
  }
}
