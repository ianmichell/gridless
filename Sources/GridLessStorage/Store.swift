import Dispatcher
import Foundation
import GridLessCore
import SQLite3

/// An incompatible database must never be overwritten.
public enum StorageError: Error { case unsupportedSchema }

private struct DatabaseError: Error {
  let code: Int32
}

private final class Connection {
  let db: OpaquePointer

  init(_ url: URL, create: Bool) throws {
    var handle: OpaquePointer?
    let flags = create ? SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE : SQLITE_OPEN_READONLY
    let result = sqlite3_open_v2(url.path, &handle, flags, nil)
    guard result == SQLITE_OK, let handle else {
      sqlite3_close(handle)
      throw DatabaseError(code: result)
    }
    db = handle
    sqlite3_busy_timeout(db, 5000)
  }

  deinit { sqlite3_close(db) }

  func run(_ sql: String, _ values: [String] = [], row: (OpaquePointer) throws -> Void = { _ in })
    throws
  {
    var statement: OpaquePointer?
    guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
      throw DatabaseError(code: sqlite3_errcode(db))
    }
    defer { sqlite3_finalize(statement) }
    for (index, value) in values.enumerated() {
      let result = sqlite3_bind_text(
        statement, Int32(index + 1), value, -1,
        unsafeBitCast(-1, to: sqlite3_destructor_type.self))
      guard result == SQLITE_OK else { throw DatabaseError(code: result) }
    }
    while true {
      let result = sqlite3_step(statement)
      if result == SQLITE_DONE { return }
      guard result == SQLITE_ROW else { throw DatabaseError(code: result) }
      try row(statement)
    }
  }

  func transaction(_ work: () throws -> Void) throws {
    try run("BEGIN IMMEDIATE")
    do {
      try work()
      try run("COMMIT")
    } catch {
      try? run("ROLLBACK")
      throw error
    }
  }

  func version() throws -> Int {
    var version = 0
    try run("PRAGMA user_version") { version = Int(sqlite3_column_int($0, 0)) }
    return version
  }
}

/// Serialises local reading and checkpoint writes.
public actor Store: Ingestion {
  private let connection: Connection

  public init(at url: URL) throws {
    let c = try Connection(url, create: true)
    try c.transaction {
      switch try c.version() {
      case 0:
        try c.run(
          """
          CREATE TABLE readings(
            id TEXT PRIMARY KEY, provider TEXT NOT NULL, source TEXT NOT NULL,
            flow TEXT NOT NULL, startUTC INTEGER NOT NULL, unit TEXT NOT NULL,
            amount REAL NOT NULL CHECK(amount >= 0), seconds INTEGER NOT NULL,
            pending INTEGER NOT NULL DEFAULT 1,
            CHECK((unit='Wh' AND seconds>0) OR (unit='W' AND seconds=0))
          ) STRICT
          """)
        try c.run("CREATE INDEX timeline ON readings(source, flow, unit, startUTC)")
        try c.run("PRAGMA user_version=1")
        fallthrough
      case 1:
        try c.run("ALTER TABLE readings ADD COLUMN origin TEXT NOT NULL DEFAULT 'measured'")
        try c.run(
          "CREATE TABLE checkpoints(provider TEXT, source TEXT, throughUTC INTEGER NOT NULL, PRIMARY KEY(provider,source)) STRICT"
        )
        try c.run("PRAGMA user_version=2")
      case 2: break
      default: throw StorageError.unsupportedSchema
      }
    }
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
      for r in readings {
        let q = r.observation.quantity.components
        try c.run(
          """
          INSERT INTO readings(id,provider,source,flow,startUTC,unit,amount,seconds,origin)
          VALUES(?,?,?,?,?,?,?,?,?)
          ON CONFLICT(id) DO UPDATE SET amount=excluded.amount, seconds=excluded.seconds, origin=excluded.origin, pending=1
          WHERE amount<>excluded.amount OR seconds<>excluded.seconds OR origin<>excluded.origin
          """,
          [
            r.id, r.source.discriminator, r.source.id.uuidString, r.observation.flow.rawValue,
            String(r.observation.startUTC), q.unit, String(q.value), String(q.duration),
            r.observation.origin.rawValue,
          ])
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
  public func pendingReadings() throws -> [Reading] {
    var rows = [Reading]()
    try connection.run(
      """
      SELECT provider,source,flow,startUTC,unit,amount,seconds,origin FROM readings
      WHERE pending=1 ORDER BY startUTC,id
      """
    ) { s in
      func field(_ i: Int32) -> String { String(cString: sqlite3_column_text(s, i)) }
      guard let origin = Origin(rawValue: field(7)), let source = UUID(uuidString: field(1)),
        let flow = Flow(rawValue: field(2))
      else { throw DataError.invalidReading }
      let value = sqlite3_column_double(s, 5)
      let quantity: Quantity =
        field(4) == "W"
        ? .power(watts: value)
        : .energy(wh: value, seconds: sqlite3_column_int64(s, 6))
      rows.append(
        try Reading(
          source: Source(field(0), id: source),
          observation: Observation(
            flow: flow,
            startUTC: sqlite3_column_int64(s, 3), quantity: quantity, origin: origin)))
    }
    return rows
  }

  // VACUUM INTO includes committed WAL pages. Publish only after checking the snapshot.
  public static func backup(from source: URL, to directory: URL) throws -> URL {
    let c = try Connection(source, create: false)
    guard try (1...2).contains(c.version()) else { throw StorageError.unsupportedSchema }
    try c.run("SELECT id FROM readings LIMIT 1")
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
