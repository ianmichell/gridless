import Foundation
import SQLite3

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

public actor Store {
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
      case 1: break
      default: throw DataError.unsupportedSchema
      }
    }
    connection = c
  }

  public func save(_ readings: [Reading]) throws {
    let c = connection
    try c.transaction {
      for r in readings {
        let q = r.quantity.components
        try c.run(
          """
          INSERT INTO readings(id,provider,source,flow,startUTC,unit,amount,seconds)
          VALUES(?,?,?,?,?,?,?,?)
          ON CONFLICT(id) DO UPDATE SET amount=excluded.amount, seconds=excluded.seconds, pending=1
          WHERE amount<>excluded.amount OR seconds<>excluded.seconds
          """,
          [
            r.id, r.provider.rawValue, r.source.uuidString, r.flow.rawValue,
            String(r.startUTC), q.unit, String(q.value), String(q.duration),
          ])
      }
    }
  }

  public func pendingReadings() throws -> [Reading] {
    var rows = [Reading]()
    try connection.run(
      """
      SELECT provider,source,flow,startUTC,unit,amount,seconds FROM readings
      WHERE pending=1 ORDER BY startUTC,id
      """
    ) { s in
      func field(_ i: Int32) -> String { String(cString: sqlite3_column_text(s, i)) }
      guard let provider = Provider(rawValue: field(0)), let source = UUID(uuidString: field(1)),
        let flow = Flow(rawValue: field(2))
      else { throw DataError.invalidReading }
      let value = sqlite3_column_double(s, 5)
      let quantity: Quantity =
        field(4) == "W"
        ? .power(watts: value)
        : .energy(wh: value, seconds: sqlite3_column_int64(s, 6))
      rows.append(
        try Reading(
          provider: provider, source: source, flow: flow,
          startUTC: sqlite3_column_int64(s, 3), quantity: quantity))
    }
    return rows
  }

  // VACUUM INTO includes committed WAL pages. Publish only after checking the snapshot.
  public static func backup(from source: URL, to directory: URL) throws -> URL {
    let c = try Connection(source, create: false)
    guard try c.version() == 1 else { throw DataError.unsupportedSchema }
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
