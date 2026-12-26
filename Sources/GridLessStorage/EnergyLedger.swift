import Foundation
import GridLessCore

extension Store {
  /// Caller supplies a stable command ID for idempotent delivery.
  public func post(_ transfer: EnergyTransfer, id: UUID, effectiveUTC: Int64) throws {
    let c = connection
    try c.transaction {
      if let prior = try c.event(id) {
        guard prior.type == "energy.posted", prior.effectiveUTC == effectiveUTC,
          try prior.transfer() == transfer
        else { throw StorageError.conflictingEvent }
        return
      }
      for evidence in transfer.evidence {
        guard let event = try c.event(evidence) else { throw StorageError.conflictingEvent }
        let observation = try event.reading().observation
        guard observation.quantity.metric == .electricalEnergy,
          observation.quantity.kind == .intervalTotal
        else { throw StorageError.conflictingEvent }
      }
      try c.append(
        transfer, id: id, stream: "transfer:" + id.uuidString, type: "energy.posted",
        effectiveUTC: effectiveUTC, correlation: id)
    }
  }

  /// Offset the original once. The original postings remain in every subsequent replay.
  public func reverse(_ id: UUID) throws {
    let c = connection
    try c.transaction {
      guard let event = try c.event(id), event.type == "energy.posted" else {
        throw StorageError.conflictingEvent
      }
      guard try c.events("WHERE supersedes=?", [id.uuidString]).isEmpty else { return }
      let transfer = try event.transfer()
      let inverse = try EnergyTransfer(
        from: transfer.to, to: transfer.from,
        milliwattHours: transfer.milliwattHours, evidence: transfer.evidence)
      try c.append(
        inverse, id: UUID(), stream: event.stream, type: "energy.reversed",
        effectiveUTC: event.effectiveUTC, correlation: id, supersedes: id)
    }
  }

  /// Replay all postings including reversals, failing on overflow.
  public func balances(through sequence: Int64 = .max) throws -> [UUID: Int64] {
    var totals = [UUID: Int64]()
    let events = try connection.events(
      """
      WHERE type IN ('energy.posted','energy.reversed') AND sequence<=? ORDER BY sequence
      """, [String(sequence)])
    for event in events {
      for (account, delta) in try event.transfer().postings {
        let (value, overflow) = totals[account, default: 0].addingReportingOverflow(delta)
        guard !overflow else { throw StorageError.corruptEvent }
        totals[account] = value
      }
    }
    return totals
  }
}

extension Connection {
  fileprivate func event(_ id: UUID) throws -> JournalEvent? {
    try events("WHERE eventID=?", [id.uuidString]).first
  }
}

extension JournalEvent {
  fileprivate func transfer() throws -> EnergyTransfer {
    try JSONDecoder().decode(EnergyTransfer.self, from: payload)
  }
}
