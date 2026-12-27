import Dispatcher
import Foundation
import GridLessCore
import SQLite3

extension Store {
  /// Enable accounting for a provider, shared by its sources and by all local processes.
  /// An explicit change to the ceiling retains the current month's usage.
  public func allowance(
    for source: Source, defaultLimit: Int, setting: Int? = nil,
    at instant: Int64 = Int64(Date().timeIntervalSince1970)
  ) throws -> MonthlyAllowance {
    let key = source.discriminator
    let start = try MonthlyAllowance.monthStart(instant)
    let limit = setting ?? defaultLimit
    guard limit >= 0 else { throw DataError.invalidReading }
    var result: MonthlyAllowance?
    try connection.transaction {
      try connection.run(
        """
        CREATE TABLE IF NOT EXISTS request_allowances(
          provider TEXT PRIMARY KEY, maximum INTEGER NOT NULL CHECK(maximum >= 0),
          monthUTC INTEGER NOT NULL, used INTEGER NOT NULL CHECK(used >= 0)
        ) STRICT
        """)
      try connection.run(
        """
        INSERT INTO request_allowances VALUES(?,?,?,0)
        ON CONFLICT(provider) DO UPDATE SET maximum=excluded.maximum WHERE ?='1'
        """, [key, String(limit), String(start), setting == nil ? "0" : "1"])
      try connection.run(
        "SELECT maximum,monthUTC,used FROM request_allowances WHERE provider=?", [key]
      ) { row in
        let used = sqlite3_column_int64(row, 1) < start ? 0 : Int(sqlite3_column_int64(row, 2))
        result = try MonthlyAllowance(maximum: Int(sqlite3_column_int64(row, 0)), used: used)
      }
    }
    guard let result else { throw StorageError.corruptEvent }
    return result
  }
}

extension Connection {
  /// Part of the same write transaction as the cooldown. Refusals roll back both reservations.
  func countAttempt(for source: Source, at instant: Int64) throws {
    var present = false
    try run("SELECT 1 FROM sqlite_master WHERE type='table' AND name='request_allowances'") { _ in
      present = true
    }
    guard present else { return }
    let start = try MonthlyAllowance.monthStart(instant)
    try run(
      """
      UPDATE request_allowances SET
        used = CASE WHEN monthUTC < CAST(?1 AS INTEGER) THEN 1 ELSE used + 1 END,
        monthUTC = max(monthUTC,CAST(?1 AS INTEGER))
      WHERE provider=?2 RETURNING used,maximum
      """, [String(start), source.discriminator]
    ) { row in
      // Throwing here rolls back both the counter and the shared cooldown.
      guard sqlite3_column_int64(row, 0) <= sqlite3_column_int64(row, 1) else {
        throw MonthlyAllowance.Exhausted()
      }
    }
  }
}
