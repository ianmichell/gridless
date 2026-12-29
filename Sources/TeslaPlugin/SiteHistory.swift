import Foundation
import GridLessCore
import PluginAPI

/// Structural diagnostics never include raw API payloads or account identifiers.
public enum HistoryIssue: Error {
  case rowCount(Int)
  case noChannels
  case wrongBoundary
  case schema
}

extension Tesla: PullPlugin {
  /// Calendar history is bounded to one completed London day. Its end is exclusive locally.
  public static func day(_ label: String, now: Date = Date()) throws -> Range<Int64> {
    guard let zone = TimeZone(identifier: "Europe/London") else { throw ProviderError.invalidInput }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    // Noon UTC is unambiguous even when the UK clocks change.
    let noon = Date(timeIntervalSince1970: Double(try GridWeek.anchor(label)) + 43200)
    guard let interval = calendar.dateInterval(of: .day, for: noon), interval.end <= now else {
      throw ProviderError.invalidInput
    }
    return Int64(interval.start.timeIntervalSince1970)..<Int64(interval.end.timeIntervalSince1970)
  }

  /// Only finished five-minute buckets, leaving one extra bucket for publication lag.
  public static func today(now: Date = Date()) throws -> Range<Int64> {
    guard let zone = TimeZone(identifier: "Europe/London") else { throw ProviderError.invalidInput }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let start = Int64(calendar.startOfDay(for: now).timeIntervalSince1970)
    let end = Int64(now.timeIntervalSince1970) / 300 * 300 - 300
    guard end > start else { throw ProviderError.invalidInput }
    return start..<end
  }

  public func pull(_ window: Range<Int64>) async throws -> [Observation] {
    let formatter = ISO8601DateFormatter()
    formatter.timeZone = TimeZone(identifier: "Europe/London")
    let start = Date(timeIntervalSince1970: Double(window.lowerBound))
    let label = String(formatter.string(from: start).prefix(10))
    if (try? Self.day(label)) != window {
      let available = try Self.today()
      guard window.lowerBound == available.lowerBound, window.upperBound <= available.upperBound,
        !window.isEmpty, window.count.isMultiple(of: 300)
      else { throw ProviderError.invalidInput }
    }
    let end = Date(timeIntervalSince1970: Double(window.upperBound - 1))
    // Use UTC for the query to avoid '+' decoding as a space in summer offsets.
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    let bytes = try await siteRead(
      "calendar_history",
      query: [
        .init(name: "kind", value: "energy"), .init(name: "period", value: "day"),
        .init(name: "start_date", value: formatter.string(from: start)),
        .init(name: "end_date", value: formatter.string(from: end)),
        .init(name: "time_zone", value: "Europe/London"),
      ])
    guard let series = try? JSONDecoder().decode(CalendarHistory.self, from: bytes).response.series
    else {
      throw HistoryIssue.schema
    }
    guard !series.isEmpty, series.count <= window.count / 300 else {
      throw HistoryIssue.rowCount(series.count)
    }
    formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    let plain = ISO8601DateFormatter()
    var starts = Set<Int64>()
    var rows = [Observation]()
    // Day requests return five-minute buckets. A missing bucket stays absent.
    for item in series {
      guard let date = formatter.date(from: item.timestamp) ?? plain.date(from: item.timestamp),
        let stamp = Int64(exactly: date.timeIntervalSince1970), window.contains(stamp),
        (stamp - window.lowerBound) % 300 == 0, starts.insert(stamp).inserted
      else { throw HistoryIssue.wrongBoundary }
      rows += try item.observations(device: point.device, window: stamp..<(stamp + 300))
    }
    guard !rows.isEmpty else { throw HistoryIssue.noChannels }
    return rows.sorted { $0.startUTC < $1.startUTC }

  }
}

private struct CalendarHistory: Decodable {
  let response: Payload
  struct Payload: Decodable {
    enum CodingKeys: String, CodingKey { case series = "time_series" }
    let series: [Bucket]
  }

  /// Direct totals and source-to-load breakdowns are separate channels, never additive.
  struct Bucket: Decodable {
    enum CodingKeys: String, CodingKey {
      case timestamp
      case solar = "solar_energy_exported"
      case grid = "grid_energy_imported"
      case gridExport = "grid_energy_exported"
      case charge = "battery_energy_imported"
      case discharge = "battery_energy_exported"
      case fromSolar = "consumer_energy_imported_from_solar"
      case fromGrid = "consumer_energy_imported_from_grid"
      case fromBattery = "consumer_energy_imported_from_battery"
      case batteryFromSolar = "battery_energy_imported_from_solar"
      case batteryFromGrid = "battery_energy_imported_from_grid"
      case solarExport = "grid_energy_exported_from_solar"
      case batteryExport = "grid_energy_exported_from_battery"
    }
    let timestamp: String
    let solar, grid, gridExport, charge, discharge, fromSolar, fromGrid, fromBattery, solarExport,
      batteryExport, batteryFromSolar, batteryFromGrid: Double?

    func observations(device: Device, window: Range<Int64>) throws -> [Observation] {
      var rows = [Observation]()
      func add(_ channel: String, _ direction: FlowDirection, _ wh: Double?) throws {
        guard let wh else { return }
        let point = try MeasurementPoint(device: device, channel: channel)
        rows.append(
          try Observation(
            point: point, direction: direction, startUTC: window.lowerBound,
            quantity: .energy(wh: wh, seconds: window.upperBound - window.lowerBound)))
      }
      try add("solar", .outbound, solar)
      try add("site-grid", .inbound, grid)
      try add("site-grid", .outbound, gridExport)
      try add("battery", .inbound, charge)
      try add("battery", .outbound, discharge)
      try add("load-from-solar", .inbound, fromSolar)
      try add("load-from-grid", .inbound, fromGrid)
      try add("load-from-battery", .inbound, fromBattery)
      try add("battery-from-solar", .inbound, batteryFromSolar)
      try add("battery-from-grid", .inbound, batteryFromGrid)
      try add("grid-from-solar", .outbound, solarExport)
      try add("grid-from-battery", .outbound, batteryExport)

      return rows
    }
  }
}
