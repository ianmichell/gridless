import Foundation
import GridLessCore

/// One local calendar day from one logical site. Never sum agreeing or conflicting sources.
struct SiteDay: Identifiable {
  struct Identity: Hashable {
    let source: Source
    let device: UUID
    let start: Int64
  }
  let id: Identity
  let samples: [Observation]
  let seconds: Int64
  var date: Date { Date(timeIntervalSince1970: Double(id.start)) }

  static func group(_ rows: [Reading], calendar: Calendar) -> [SiteDay] {
    let grouped = Dictionary(grouping: rows) { row in
      Identity(
        source: row.source, device: row.observation.point.device.id,
        start: Int64(
          calendar.startOfDay(for: Date(timeIntervalSince1970: Double(row.observation.startUTC)))
            .timeIntervalSince1970)
      )
    }
    return grouped.compactMap { key, entries in
      let start = Date(timeIntervalSince1970: Double(key.start))
      guard let day = calendar.dateInterval(of: .day, for: start), day.start == start else {
        return nil
      }
      let samples = entries.map(\.observation)
      guard !samples.isEmpty else { return nil }
      return SiteDay(id: key, samples: samples, seconds: Int64(day.duration))
    }.sorted { $0.date > $1.date }
  }

  /// Only direct measurements with the requested direction qualify. Zero is a reading.
  func kWh(_ channel: String, _ direction: FlowDirection) -> Double? {
    let matches = samples.filter { $0.point.channel == channel && $0.direction == direction }
    var next = id.start
    var wh = 0.0
    for sample in matches.sorted(by: { $0.startUTC < $1.startUTC }) {
      guard sample.startUTC == next else { return nil }
      next += sample.quantity.seconds
      wh += sample.quantity.value
    }
    guard next == id.start + seconds else { return nil }
    return wh / 1000
  }

  /// Only combine mutually exclusive destinations or sources. Never add a total to its components.
  var householdKWh: Double? {
    sum(["load-from-grid", "load-from-solar", "load-from-battery"], .inbound)
  }

  var chargeKWh: Double? {
    kWh("battery", .inbound) ?? sum(["battery-from-grid", "battery-from-solar"], .inbound)
  }

  var exportKWh: Double? {
    kWh("site-grid", .outbound) ?? sum(["grid-from-battery", "grid-from-solar"], .outbound)
  }

  private func sum(_ channels: [String], _ direction: FlowDirection) -> Double? {
    let totals = channels.compactMap { kWh($0, direction) }
    return totals.count == channels.count ? totals.reduce(0, +) : nil
  }

  func difference(from meter: EnergyTotal) -> Double? {
    guard meter.count == meter.expected, let measured = meter.kWh,
      let site = kWh("site-grid", .inbound)
    else { return nil }
    return site - measured
  }
}

extension Reading {
  var isSiteEnergy: Bool {
    let sample = observation
    return sample.point.device.category == "distribution"
      && sample.quantity.metric == .electricalEnergy && sample.quantity.kind == .intervalTotal
      && sample.origin == .measured
      && [
        "solar", "site-grid", "battery", "load-from-solar", "load-from-grid", "load-from-battery",
        "grid-from-solar", "grid-from-battery", "battery-from-solar", "battery-from-grid",
      ].contains(sample.point.channel)
  }
}
