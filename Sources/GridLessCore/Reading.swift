import Foundation

/// Invalid canonical values are rejected before persistence.
public enum DataError: Error { case invalidReading, invalidTariff, invalidSource }

/// A connection alias and opaque namespace. Never use a physical meter number here.
public struct Source: Hashable, Codable, Sendable {
  public let discriminator: String
  public let id: UUID

  /// Accepts stable lowercase ASCII names, including legacy unqualified names.
  public init(_ discriminator: String, id: UUID) throws {
    guard (1...64).contains(discriminator.utf8.count),
      discriminator.allSatisfy({
        $0.isASCII && ($0.isLowercase || $0.isNumber || ".-".contains($0))
      })
    else { throw DataError.invalidSource }
    self.discriminator = discriminator
    self.id = id
  }
}

/// How an observation was produced, independent of its unit.
public enum Origin: String, Codable, Sendable { case measured, estimated, derived, forecast }

/// A point is local to a device. Two feeds can share the same point.
public struct MeasurementPoint: Codable, Hashable, Sendable {
  public let device: Device
  public let channel: String

  /// Stable configuration key, e.g. "ac-input" or "phase-2".
  public init(device: Device, channel: String) throws {
    guard (1...48).contains(channel.utf8.count),
      channel.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
    else { throw DataError.invalidReading }
    self.device = device
    self.channel = channel
  }
}

/// A physical or logical asset. Configured categories can include third-party types.
public struct Device: Codable, Hashable, Sendable {
  public let id: UUID
  public let category: String
  public let siteID: UUID?
  public init(id: UUID, category: String, siteID: UUID? = nil) {
    self.id = id
    self.category = category
    self.siteID = siteID
  }
}

/// Direction relative to the measurement point. Positive net values mean inbound.
public enum FlowDirection: String, Codable, Sendable { case inbound, outbound, net }

/// A plugin supplies observations without assigning provider provenance.
public struct Observation: Equatable, Codable, Sendable {
  public let point: MeasurementPoint
  public let direction: FlowDirection?
  public let startUTC: Int64
  public let quantity: Quantity
  public let origin: Origin

  /// Time is in Unix seconds. Intervals include their start and exclude their end.
  public init(
    point: MeasurementPoint, direction: FlowDirection? = nil, startUTC: Int64,
    quantity: Quantity, origin: Origin = .measured
  ) throws {
    try quantity.validate(direction: direction)
    guard !startUTC.addingReportingOverflow(quantity.seconds).overflow else {
      throw DataError.invalidReading
    }
    self.point = point
    self.direction = direction
    self.startUTC = startUTC
    self.quantity = quantity
    self.origin = origin
  }
}

/// One source-attributed sample. Values and quality can be corrected without changing identity.
public struct Reading: Equatable, Codable, Sendable {
  public let source: Source
  public let observation: Observation
  public init(source: Source, observation: Observation) {
    self.source = source
    self.observation = observation
  }

  /// A stable stream key distinguishes simultaneous channels, directions and sampling kinds.
  public var streamID: String {
    let sample = observation
    return [
      source.discriminator, source.id.uuidString, sample.point.device.id.uuidString,
      sample.point.channel, sample.quantity.metric.rawValue,
      sample.direction?.rawValue ?? "none", sample.quantity.kind.rawValue,
    ].joined(separator: ":")
  }

  public var id: String { "\(streamID):\(observation.startUTC)" }
}

// Decoded payloads must pass the same invariants as newly submitted observations.
extension Source {
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    try self.init(
      values.decode(String.self, forKey: .discriminator), id: values.decode(UUID.self, forKey: .id))
  }
}

extension MeasurementPoint {
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    try self.init(
      device: values.decode(Device.self, forKey: .device),
      channel: values.decode(String.self, forKey: .channel))
  }
}

extension Observation {
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    try self.init(
      point: values.decode(MeasurementPoint.self, forKey: .point),
      direction: values.decodeIfPresent(FlowDirection.self, forKey: .direction),
      startUTC: values.decode(Int64.self, forKey: .startUTC),
      quantity: values.decode(Quantity.self, forKey: .quantity),
      origin: values.decode(Origin.self, forKey: .origin))
  }
}
