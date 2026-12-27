import Foundation
import GridLessCore
import SQLite3

/// Versioned, source-attributed event in local commit order.
public struct JournalEvent: Sendable {
  public let sequence: Int64
  public let id: UUID
  public let stream: String
  public let version: Int64
  public let type: String
  public let effectiveUTC: Int64
  public let postedUTC: Int64
  public let correlation: UUID
  public let supersedes: UUID?
  public let payload: Data

  /// Replay requires no configuration, network calls or installed integrations.
  public func reading() throws -> Reading {
    guard type == "measurement.recorded" || type == "measurement.corrected" else {
      throw StorageError.corruptEvent
    }
    let result = try JSONDecoder().decode(Reading.self, from: payload)
    guard result.streamID == stream, result.observation.startUTC == effectiveUTC else {
      throw StorageError.corruptEvent
    }
    return result
  }
}

extension Store {
  /// Latest observations starting in a half-open UTC window, including corrections.
  public func measurements(in window: Range<Int64>) throws -> [Reading] {
    try connection.project(through: .max, pendingOnly: false, window: window)
  }

  /// Return audit history in sequence order, including superseded facts.
  public func events(after sequence: Int64 = 0) throws -> [JournalEvent] {
    try connection.events("WHERE sequence > ? ORDER BY sequence", [String(sequence)])
  }
}

extension Connection {
  func events(_ predicate: String, _ bindings: [String]) throws -> [JournalEvent] {
    var result = [JournalEvent]()
    try run(
      """
      SELECT sequence,eventID,stream,version,type,schemaVersion,effectiveUTC,postedUTC,
             correlation,coalesce(supersedes,''),payload FROM events e
      \(predicate)
      """, bindings
    ) { row in
      func field(_ index: Int32) -> String { String(cString: sqlite3_column_text(row, index)) }
      guard sqlite3_column_int64(row, 5) == 1 else { throw StorageError.unsupportedSchema }
      guard let id = UUID(uuidString: field(1)), let correlation = UUID(uuidString: field(8))
      else { throw StorageError.corruptEvent }
      result.append(
        JournalEvent(
          sequence: sqlite3_column_int64(row, 0), id: id, stream: field(2),
          version: sqlite3_column_int64(row, 3), type: field(4),
          effectiveUTC: sqlite3_column_int64(row, 6),
          postedUTC: sqlite3_column_int64(row, 7), correlation: correlation,
          supersedes: UUID(uuidString: field(9)), payload: Data(field(10).utf8)))
    }
    return result
  }

  /// Call inside BEGIN IMMEDIATE to serialize version allocation across connections.
  func append<T: Encodable>(
    _ payload: T, id: UUID, stream: String, type: String,
    effectiveUTC: Int64, correlation: UUID, supersedes: UUID? = nil
  ) throws {
    let json = String(decoding: try JSONEncoder().encode(payload), as: UTF8.self)
    try run(
      """
      INSERT INTO events(eventID,stream,version,type,schemaVersion,effectiveUTC,postedUTC,
                         correlation,supersedes,payload)
      VALUES(?1,?2,(SELECT coalesce(max(version),0)+1 FROM events WHERE stream=?2),
             ?3,1,?4,unixepoch(),?5,nullif(?6,''),?7)
      """,
      [
        id.uuidString, stream, type, String(effectiveUTC), correlation.uuidString,
        supersedes?.uuidString ?? "", json,
      ])
  }

  func record(_ reading: Reading, correlation: UUID, acknowledged: Bool = false) throws {
    let sample = reading.observation
    let previous = try events(
      """
      WHERE stream=? AND effectiveUTC=? ORDER BY sequence DESC LIMIT 1
      """, [reading.streamID, String(sample.startUTC)]
    ).first
    if try previous?.reading() == reading { return }
    let id = UUID()
    try append(
      reading, id: id, stream: reading.streamID,
      type: previous == nil ? "measurement.recorded" : "measurement.corrected",
      effectiveUTC: sample.startUTC, correlation: correlation, supersedes: previous?.id)
    if acknowledged { try run("INSERT INTO acknowledged VALUES(?)", [id.uuidString]) }
  }

  /// SQL projection over immutable facts. An old cut excludes later corrections.
  func project(through sequence: Int64, pendingOnly: Bool, window: Range<Int64>? = nil) throws
    -> [Reading]
  {
    let bounds = window == nil ? "" : "AND e.effectiveUTC>=?2 AND e.effectiveUTC<?3"
    var parameters = [String(sequence)]
    if let window { parameters += [String(window.lowerBound), String(window.upperBound)] }
    let pending =
      pendingOnly ? "AND NOT EXISTS(SELECT 1 FROM acknowledged a WHERE a.eventID=e.eventID)" : ""
    return try events(
      """
      WHERE e.sequence<=?1 AND e.type IN ('measurement.recorded','measurement.corrected')
        AND NOT EXISTS(SELECT 1 FROM events next WHERE next.supersedes=e.eventID AND next.sequence<=?1)
        \(bounds)
        \(pending)
      ORDER BY effectiveUTC,stream
      """, parameters
    ).map { try $0.reading() }
  }
}
