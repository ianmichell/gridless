import Foundation
import SQLite3

/// An incompatible database must never be overwritten.
public enum StorageError: Error { case unsupportedSchema, corruptEvent, conflictingEvent }

struct DatabaseError: Error {
  let code: Int32
}

final class Connection {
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
