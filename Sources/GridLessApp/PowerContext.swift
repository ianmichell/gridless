import Foundation
import GridLessCore

/// A time-aligned view for inspection. This is not an attribution of home load to heating.
/// Only preceding observations qualify, so later reports cannot leak into a prediction.
struct PowerContext: Identifiable {
  struct Temperature {
    let value: Double
    let stamp: Date
    let estimated: Bool
  }
  let id: String
  let stamp: Date
  let pump: Bool
  let watts: Double
  let outside: Temperature?
  let zones: [String: Temperature]

  static func match(readings: [Reading], reports: [HeatPumpSnapshot]) -> [PowerContext] {
    let power = readings.filter { reading in
      let o = reading.observation
      let p = o.point
      return o.quantity.metric == .activePower && o.quantity.kind == .instantaneous
        && o.direction == .inbound && o.origin == .measured
        && ((p.device.category == "distribution" && p.channel == "load")
          || (p.device.category == "heat-pump" && p.channel == "electricity-input"))
    }.sorted { $0.observation.startUTC > $1.observation.startUTC }.prefix(24)
    let outdoor = readings.filter {
      let o = $0.observation
      return o.point.channel == "outdoor-air" && o.quantity.metric == .temperature
        && o.quantity.kind == .instantaneous && (o.origin == .estimated || o.origin == .measured)
    }
    return power.map { reading in
      let o = reading.observation
      let stamp = Date(timeIntervalSince1970: Double(o.startUTC))
      func recent(_ time: Date) -> Bool { (0...900).contains(stamp.timeIntervalSince(time)) }
      var zones = [String: Temperature]()
      for report in reports {
        for zone in report.zones {
          guard let name = report.name ?? zone.name, let time = zone.celsius.timestamp,
            let value = zone.celsius.value, recent(time)
          else { continue }
          let label = name + (report.zones.count > 1 ? " · " + (zone.name ?? "Zone") : "")
          if let existing = zones[label], existing.stamp >= time { continue }
          zones[label] = Temperature(value: value, stamp: time, estimated: false)
        }
      }
      let candidates = outdoor.filter {
        recent(Date(timeIntervalSince1970: Double($0.observation.startUTC)))
      }
      let measured = candidates.filter { $0.observation.origin == .measured }
      let preferred = measured.isEmpty ? candidates : measured
      var outside: Temperature?
      if Set(preferred.map(\.streamID)).count == 1,
        let sample = preferred.max(by: { $0.observation.startUTC < $1.observation.startUTC })?
          .observation
      {
        outside = Temperature(
          value: sample.quantity.value, stamp: Date(timeIntervalSince1970: Double(sample.startUTC)),
          estimated: sample.origin == .estimated)
      }
      return PowerContext(
        id: reading.streamID + "-" + String(o.startUTC), stamp: stamp,
        pump: o.point.device.category == "heat-pump", watts: o.quantity.value, outside: outside,
        zones: zones)
    }
  }
}
