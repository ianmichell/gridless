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

  public let activity: Report<String>?
  public let mode: Report<String>?
  public let zones: [Zone]
  public let targetCelsius: Report<Double>?

  public init(
    activity: Report<String>?, mode: Report<String>?, zones: [Zone], targetCelsius: Report<Double>?
  ) {
    self.activity = activity
    self.mode = mode
    self.zones = zones
    self.targetCelsius = targetCelsius
  }
}
