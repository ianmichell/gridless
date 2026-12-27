import Foundation

/// Energy ratio for one heat pump, over matching measured intervals within a requested window.
/// Inputs include standby consumption. This is a projection, never another ledger measurement.
public struct HeatPumpPerformance: Sendable {
  public let electricityWh: Double
  public let deliveredHeatWh: Double
  public let matchedSeconds: Int64
  public let requestedSeconds: Int64

  /// A ratio of totals weights intervals by electricity consumed. No input means no defined COP.
  public var coefficientOfPerformance: Double? {
    guard electricityWh > 0 else { return nil }
    let ratio = deliveredHeatWh / electricityWh
    return ratio.isFinite ? ratio : nil
  }

  /// Pass the latest corrected readings for a single installation. Reject multiple heat pumps,
  /// duplicated channels or overlapping totals rather than silently choosing a boundary.
  public init?(readings: [Reading], window: Range<Int64>) {
    guard !window.isEmpty,
      !window.upperBound.subtractingReportingOverflow(window.lowerBound).overflow
    else { return nil }
    var inputs = [Range<Int64>: Double]()
    var outputs = [Range<Int64>: Double]()
    var owner: Source?
    var pump: Device?
    for reading in readings {
      let sample = reading.observation
      let point = sample.point
      let quantity = sample.quantity
      guard point.device.category == "heat-pump", sample.origin == .measured,
        quantity.kind == .intervalTotal, window.contains(sample.startUTC),
        quantity.seconds > 0, quantity.unit == "Wh", quantity.value.isFinite, quantity.value >= 0
      else { continue }
      let (end, overflow) = sample.startUTC.addingReportingOverflow(quantity.seconds)
      guard !overflow, end <= window.upperBound else { continue }
      let interval = sample.startUTC..<end
      switch (point.channel, quantity.metric, sample.direction) {
      case ("electricity-input", .electricalEnergy, .inbound):
        guard inputs.updateValue(quantity.value, forKey: interval) == nil else { return nil }
      case ("heat-output", .thermalEnergy, .outbound):
        guard outputs.updateValue(quantity.value, forKey: interval) == nil else { return nil }
      default: continue
      }
      guard owner == nil || owner == reading.source, pump == nil || pump == point.device else {
        return nil
      }
      owner = reading.source
      pump = point.device
    }
    var electricity = 0.0
    var heat = 0.0
    var seconds: Int64 = 0
    var previous = window.lowerBound
    for interval in Set(inputs.keys).union(outputs.keys).sorted(by: {
      $0.lowerBound < $1.lowerBound
    }) {
      guard interval.lowerBound >= previous else { return nil }
      previous = interval.upperBound
      guard let input = inputs[interval], let output = outputs[interval] else { continue }
      electricity += input
      heat += output
      seconds += interval.upperBound - interval.lowerBound
    }
    guard seconds > 0, electricity.isFinite, heat.isFinite else { return nil }
    electricityWh = electricity
    deliveredHeatWh = heat
    matchedSeconds = seconds
    requestedSeconds = window.upperBound - window.lowerBound
  }
}
