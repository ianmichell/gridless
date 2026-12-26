/// Stable canonical definitions. Electrical and thermal energy have distinct meanings.
public enum Metric: String, Codable, Sendable {
  case activePower, reactivePower, apparentPower, electricalEnergy, thermalEnergy
  case voltage, current, frequency, temperature, stateOfCharge, humidity, powerFactor, flowRate

  public var unit: String {
    switch self {
    case .activePower: "W"
    case .reactivePower: "var"
    case .apparentPower: "VA"
    case .electricalEnergy, .thermalEnergy: "Wh"
    case .voltage: "V"
    case .current: "A"
    case .frequency: "Hz"
    case .temperature: "°C"
    case .stateOfCharge, .humidity: "%"
    case .powerFactor: "1"
    case .flowRate: "L/s"
    }
  }
}

/// Cumulative registers are snapshots and cannot be summed like interval totals.
public enum MeasurementKind: String, Codable, Sendable {
  case instantaneous, intervalTotal, intervalAverage, cumulative, minimum, maximum
}

/// A magnitude expressed in the metric's canonical unit. Observation validates the combination.
public struct Quantity: Equatable, Codable, Sendable {
  public let metric: Metric
  public let value: Double
  public let kind: MeasurementKind
  public let seconds: Int64
  public let unit: String

  public init(
    _ metric: Metric, value: Double, kind: MeasurementKind = .instantaneous, seconds: Int64 = 0
  ) {
    self.metric = metric
    self.value = value
    self.kind = kind
    self.seconds = seconds
    self.unit = metric.unit
  }

  func validate(direction: FlowDirection?) throws {
    let energy = metric == .electricalEnergy || metric == .thermalEnergy
    let directional =
      energy || [.activePower, .reactivePower, .apparentPower, .flowRate].contains(metric)
    let snapshot = kind == .instantaneous || kind == .cumulative
    guard value.isFinite, unit == metric.unit, snapshot ? seconds == 0 : seconds > 0,
      energy == (kind == .intervalTotal || kind == .cumulative),
      directional == (direction != nil),
      value >= 0 || direction == .net || metric == .temperature || metric == .powerFactor,
      ![.stateOfCharge, .humidity].contains(metric) || value <= 100,
      metric != .powerFactor || abs(value) <= 1
    else { throw DataError.invalidReading }
  }

  public static func power(watts: Double) -> Quantity { Quantity(.activePower, value: watts) }
  public static func power(kilowatts: Double) -> Quantity { .power(watts: kilowatts * 1000) }
  public static func energy(wh: Double, seconds: Int64) -> Quantity {
    Quantity(.electricalEnergy, value: wh, kind: .intervalTotal, seconds: seconds)
  }
  public static func energy(kilowattHours: Double, seconds: Int64) -> Quantity {
    .energy(wh: kilowattHours * 1000, seconds: seconds)
  }
}
