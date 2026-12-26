/// Direction and physical boundary of an electrical measurement.
public enum Flow: String, Sendable {
  case gridImport, gridExport, batteryCharge, batteryDischarge, homeLoad, evCharge, solar
}
/// Instantaneous power or a total over a half-open interval. Direction belongs to Flow.
public enum Quantity: Equatable, Sendable {
  case energy(wh: Double, seconds: Int64)
  case power(watts: Double)

  public var components: (unit: String, value: Double, duration: Int64) {
    switch self {
    case .energy(let wh, let seconds): ("Wh", wh, seconds)
    case .power(let watts): ("W", watts, 0)
    }
  }
}

extension Quantity {
  /// Normalise a power magnitude without changing sampling semantics.
  public static func power(kilowatts: Double) -> Quantity {
    .power(watts: kilowatts * 1000)
  }

  /// Normalise an interval total without inferring duration from cadence.
  public static func energy(kilowattHours: Double, seconds: Int64) -> Quantity {
    .energy(wh: kilowattHours * 1000, seconds: seconds)
  }
}
