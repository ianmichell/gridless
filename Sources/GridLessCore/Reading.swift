import Foundation

/// Invalid canonical values are rejected before persistence.
public enum DataError: Error { case invalidReading, invalidTariff, invalidSource }

/// A connection alias and opaque namespace. Never use a physical meter number here.
public struct Source: Hashable, Sendable {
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
public enum Origin: String, Sendable { case measured, estimated, derived, forecast }

/// A plugin supplies observations without assigning its own provenance.
public struct Observation: Equatable, Sendable {
  public let flow: Flow
  public let startUTC: Int64
  public let quantity: Quantity
  public let origin: Origin

  /// Validates a directional magnitude and UTC Unix timestamp in whole seconds.
  public init(flow: Flow, startUTC: Int64, quantity: Quantity, origin: Origin = .measured) throws {
    let fields = quantity.components
    guard fields.value.isFinite, fields.value >= 0,
      fields.unit == "W" || fields.duration > 0,
      !startUTC.addingReportingOverflow(fields.duration).overflow
    else { throw DataError.invalidReading }
    self.flow = flow
    self.startUTC = startUTC
    self.quantity = quantity
    self.origin = origin
  }
}

/// A source-attributed observation. Each connection represents one measurement boundary.
public struct Reading: Equatable, Sendable {
  public let source: Source
  public let observation: Observation
  public init(source: Source, observation: Observation) {
    self.source = source
    self.observation = observation
  }

  /// Preserves the v1 key across corrections and upgrades.
  public var id: String {
    let sample = observation
    return
      "v1-\(source.discriminator)-\(source.id)-\(sample.flow.rawValue)-\(sample.quantity.components.unit)-\(sample.startUTC)"
  }
}
