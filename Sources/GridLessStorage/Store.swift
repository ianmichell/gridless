import Dispatcher
import Foundation
import GridLessCore
import SQLite3

/// Serialises immutable event writes and mutable ingestion progress.
public actor Store: Ingestion, RequestBudget {
  let connection: Connection

  /// Migrate atomically before accepting new events.
  public init(at url: URL) throws {
    let c = try Connection(url, create: true)
    try c.transaction { try c.migrate() }
    // A dashboard replay may outlive a write timeout. Keep its snapshot independent
    // of ingestion and request reservations. Only change supported local journals.
    try c.run("PRAGMA journal_mode=WAL")
    try c.run("SELECT 1 FROM events LIMIT 1")
    connection = c
  }

  /// Open an existing journal for presentation without creating files or running migrations.
  public init(readOnly url: URL) throws {
    let c = try Connection(url, create: false)
    guard try c.version() == 3 else { throw StorageError.unsupportedSchema }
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
  public func reserveRequest(
    for source: Source, at now: Int64, cooldown: Int64, retryAfter401: Bool = false
  ) throws -> Bool {
    guard cooldown > 0, !now.addingReportingOverflow(cooldown).overflow else {
      throw DataError.invalidReading
    }
    let c = connection
    var reserved = false
    let key = source.discriminator + ":" + source.id.uuidString
    try c.transaction {
      // Older clients recorded only the deadline. An explicit user-confirmed 401 can
      // consume one retry on that legacy slot. New attempts default to blocked.
      try c.run(
        "CREATE TABLE IF NOT EXISTS auth_retry(source TEXT PRIMARY KEY, eligible INTEGER NOT NULL) STRICT"
      )
      var eligible = retryAfter401
      try c.run("SELECT eligible FROM auth_retry WHERE source=?", [key]) { row in
        eligible = retryAfter401 && sqlite3_column_int(row, 0) == 1
      }
      try c.run(
        """
        INSERT INTO attempts(source,nextUTC) VALUES(?,?)
        ON CONFLICT(source) DO UPDATE SET nextUTC=excluded.nextUTC
        WHERE nextUTC<=? OR ?='1' RETURNING nextUTC
        """,
        [key, String(now + cooldown), String(now), eligible ? "1" : "0"]
      ) { _ in
        reserved = true
      }
      if reserved {
        try c.countAttempt(for: source, at: now)
        try c.run("INSERT OR REPLACE INTO auth_retry VALUES(?,0)", [key])
      }
    }
    return reserved
  }

  /// Only the original failed authentication can open a single manual retry.
  public func markUnauthorized(for source: Source, deadline: Int64) throws {
    try connection.run(
      """
      UPDATE auth_retry SET eligible=1 WHERE source=?1
        AND EXISTS(SELECT 1 FROM attempts WHERE source=?1 AND nextUTC=?2)
      """, [source.discriminator + ":" + source.id.uuidString, String(deadline)])
  }
}

extension Store {
  /// Server deadlines can extend the local cooldown, never shorten it.
  public func postpone(_ source: Source, until deadline: Int64) throws {
    try connection.run(
      "UPDATE attempts SET nextUTC=max(nextUTC,CAST(? AS INTEGER)) WHERE source=?",
      [String(deadline), source.discriminator + ":" + source.id.uuidString])
  }

  public func nextAttempt(for source: Source) throws -> Int64? {
    var next: Int64?
    try connection.run(
      "SELECT nextUTC FROM attempts WHERE source=?",
      [source.discriminator + ":" + source.id.uuidString]
    ) { next = sqlite3_column_int64($0, 0) }
    return next
  }
}
