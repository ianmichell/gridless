import Foundation

/// One reconciled electrical movement, independent of the number of supporting meters.
/// Integer milliwatt-hours keep paired postings exactly balanced.
public struct EnergyTransfer: Codable, Equatable, Sendable {
  public let from: UUID
  public let to: UUID
  public let milliwattHours: Int64
  public let evidence: [UUID]

  /// Account IDs must differ. Evidence identifies original measurement events.
  public init(from: UUID, to: UUID, milliwattHours: Int64, evidence: [UUID]) throws {
    guard from != to, milliwattHours > 0 else { throw DataError.invalidReading }
    self.from = from
    self.to = to
    self.milliwattHours = milliwattHours
    self.evidence = evidence
  }

  /// Signed change by account. A reversal swaps accounts.
  public var postings: [UUID: Int64] {
    [from: -milliwattHours, to: milliwattHours]
  }
}

extension EnergyTransfer {
  public init(from decoder: Decoder) throws {
    let values = try decoder.container(keyedBy: CodingKeys.self)
    try self.init(
      from: values.decode(UUID.self, forKey: .from), to: values.decode(UUID.self, forKey: .to),
      milliwattHours: values.decode(Int64.self, forKey: .milliwattHours),
      evidence: values.decode([UUID].self, forKey: .evidence))
  }
}
