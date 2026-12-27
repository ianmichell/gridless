import Foundation

/// Each status and temperature carries its own provider timestamp. Missing means unknown.
public struct HeatPumpSnapshot: Sendable, Codable, Equatable {
  public struct Report<Value: Sendable & Codable & Equatable>: Sendable, Codable, Equatable {
    public let timestamp: Date?
    public let value: Value?
    public init(timestamp: Date?, value: Value?) {
      self.timestamp = timestamp
      self.value = value
    }
  }

  /// Zone names are display labels, not durable stream IDs.
  public struct Zone: Sendable, Codable, Equatable {
    public let name: String?
    public let celsius: Report<Double>
    public init(name: String?, celsius: Report<Double>) {
      self.name = name
      self.celsius = celsius
    }
  }

  /// Supplier display name, never a physical sensor identifier.
  public let name: String?
  public let activity: Report<String>?
  public let mode: Report<String>?
  public let zones: [Zone]
  public let targetCelsius: Report<Double>?

  public init(
    name: String? = nil, activity: Report<String>?, mode: Report<String>?, zones: [Zone],
    targetCelsius: Report<Double>?
  ) {
    self.name = name
    self.activity = activity
    self.mode = mode
    self.zones = zones.map { Zone(name: $0.name, celsius: Self.temperature($0.celsius)) }
    self.targetCelsius = targetCelsius.map(Self.temperature)
  }

  /// Preserve the timestamp when a provider reports a value below absolute zero.
  private static func temperature(_ report: Report<Double>) -> Report<Double> {
    guard let value = report.value, value.isFinite, value >= -273.15 else {
      return Report(timestamp: report.timestamp, value: nil)
    }
    return report
  }

  /// Apply the same physical checks to historical snapshots without rewriting the journal.
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    try self.init(
      name: values.decodeIfPresent(String.self, forKey: .name),
      activity: values.decodeIfPresent(Report<String>.self, forKey: .activity),
      mode: values.decodeIfPresent(Report<String>.self, forKey: .mode),
      zones: values.decode([Zone].self, forKey: .zones),
      targetCelsius: values.decodeIfPresent(Report<Double>.self, forKey: .targetCelsius))
  }
}
