import Dispatcher
import Foundation
import GridLessCore
import SQLite3

/// Serialises immutable event writes and mutable ingestion progress.
public actor Store: Ingestion {
  let connection: Connection

  /// Migrate atomically before accepting new events.
  public init(at url: URL) throws {
    let c = try Connection(url, create: true)
    try c.transaction { try c.migrate() }
    connection = c
  }

  public func cursor(for source: Source) throws -> Int64? {
    var through: Int64?
    try connection.run(
      "SELECT throughUTC FROM checkpoints WHERE provider=? AND source=?",
      [source.discriminator, source.id.uuidString]
    ) { through = sqlite3_column_int64($0, 0) }
    return through
  }

  /// Persist corrections and cursor progress atomically.
  public func commit(_ readings: [Reading], checkpoint: Checkpoint? = nil) throws {
    let c = connection
    try c.transaction {
      let correlation = UUID()
      for reading in readings {
        try Task.checkCancellation()
        try c.record(reading, correlation: correlation)
      }
      if let checkpoint {
        try c.run(
          """
          INSERT INTO checkpoints VALUES(?,?,?)
          ON CONFLICT(provider,source) DO UPDATE SET throughUTC=max(throughUTC,excluded.throughUTC)
          """,
          [
            checkpoint.source.discriminator, checkpoint.source.id.uuidString,
            String(checkpoint.through),
          ])
      }
    }
  }

  /// Latest corrected values, optionally as known at a local event sequence.
  public func measurements(through sequence: Int64 = .max) throws -> [Reading] {
    try connection.project(through: sequence, pendingOnly: false)
  }

  /// Pending status belongs to the local sync queue, outside the immutable journal.
  public func pendingReadings() throws -> [Reading] {
    try connection.project(through: .max, pendingOnly: true)
  }

  // VACUUM INTO includes committed WAL pages. Publish only after checking the snapshot.
  public static func backup(from source: URL, to directory: URL) throws -> URL {
    let c = try Connection(source, create: false)
    guard try (1...3).contains(c.version()) else { throw StorageError.unsupportedSchema }
    try c.run(
      c.version() == 3 ? "SELECT eventID FROM events LIMIT 1" : "SELECT id FROM readings LIMIT 1")
    let fm = FileManager.default
    let staging = source.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: staging) }
    try c.run("VACUUM INTO ?", [staging.path])
    let snapshot = try Connection(staging, create: false)
    var valid = false
    try snapshot.run("PRAGMA integrity_check") { s in
      valid = String(cString: sqlite3_column_text(s, 0)) == "ok"
    }
    guard valid else { throw DatabaseError(code: SQLITE_CORRUPT) }
    try fm.createDirectory(at: directory, withIntermediateDirectories: true)
    let stamp = Date.now.ISO8601Format().replacingOccurrences(of: ":", with: "-")
    let destination = directory.appendingPathComponent("GridLess-\(stamp)-\(UUID()).sqlite")
    try fm.moveItem(at: staging, to: destination)
    return destination
  }
}

extension Store {
  /// Reserve a manual request across processes. A failed request still consumes the slot.
  public func reserveRequest(for source: Source, at now: Int64, cooldown: Int64) throws -> Bool {
    guard cooldown > 0, !now.addingReportingOverflow(cooldown).overflow else {
      throw DataError.invalidReading
    }
    let c = connection
    var reserved = false
    try c.transaction {
      try c.run(
        """
        INSERT INTO attempts(source,nextUTC) VALUES(?,?)
        ON CONFLICT(source) DO UPDATE SET nextUTC=excluded.nextUTC
        WHERE nextUTC<=? RETURNING nextUTC
        """,
        [source.discriminator + ":" + source.id.uuidString, String(now + cooldown), String(now)]
      ) { _ in
        reserved = true
      }
    }
    return reserved
  }
}
