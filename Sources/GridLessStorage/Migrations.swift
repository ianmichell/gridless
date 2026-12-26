import Foundation
import GridLessCore
import SQLite3

extension Connection {
  func migrate() throws {
    let old = try version()
    guard (0...3).contains(old) else { throw StorageError.unsupportedSchema }
    guard old < 3 else { return }
    if old < 2 {
      try run(
        """
        CREATE TABLE checkpoints(provider TEXT, source TEXT, throughUTC INTEGER NOT NULL,
          PRIMARY KEY(provider,source)) STRICT
        """)
    }
    try run(
      """
      CREATE TABLE events(
        sequence INTEGER PRIMARY KEY, eventID TEXT UNIQUE NOT NULL,
        stream TEXT NOT NULL, version INTEGER NOT NULL, type TEXT NOT NULL,
        schemaVersion INTEGER NOT NULL, effectiveUTC INTEGER NOT NULL, postedUTC INTEGER NOT NULL,
        correlation TEXT NOT NULL, supersedes TEXT UNIQUE REFERENCES events(eventID),
        payload TEXT NOT NULL, UNIQUE(stream, version)
      ) STRICT
      """)
    try run("CREATE INDEX history ON events(stream, effectiveUTC, sequence)")
    try run("CREATE TABLE acknowledged(eventID TEXT PRIMARY KEY) STRICT")
    try run("CREATE TABLE attempts(source TEXT PRIMARY KEY, nextUTC INTEGER NOT NULL) STRICT")
    for operation in ["UPDATE", "DELETE"] {
      try run(
        """
        CREATE TRIGGER prevent_\(operation) BEFORE \(operation) ON events
        BEGIN SELECT RAISE(ABORT,'append only'); END
        """)
    }
    // SQLite REPLACE may otherwise delete a conflicting row without firing DELETE triggers.
    try run(
      """
      CREATE TRIGGER prevent_replacement BEFORE INSERT ON events
      WHEN EXISTS(SELECT 1 FROM events WHERE eventID=NEW.eventID OR sequence=NEW.sequence
        OR (stream=NEW.stream AND version=NEW.version) OR supersedes=NEW.supersedes)
      BEGIN SELECT RAISE(ABORT,'duplicate event'); END
      """)
    if old > 0 {
      try importLegacy(version: old)
      try run("ALTER TABLE readings RENAME TO legacy_readings")
    }
    try run("PRAGMA user_version=3")
  }

  /// Old stores had no device registry. Use a source-scoped device alias until configured.
  private func importLegacy(version: Int) throws {
    let origin = version == 1 ? "'measured'" : "origin"
    let correlation = UUID()
    try run(
      """
      SELECT provider,source,flow,startUTC,unit,amount,seconds,pending,\(origin)
      FROM readings ORDER BY startUTC,id
      """
    ) { row in
      func field(_ i: Int32) -> String { String(cString: sqlite3_column_text(row, i)) }
      guard let id = UUID(uuidString: field(1)), let quality = Origin(rawValue: field(8)) else {
        throw DataError.invalidReading
      }
      let category: String
      let channel: String
      let direction: FlowDirection
      switch field(2) {
      case "gridImport": (category, channel, direction) = ("meter", "grid", .inbound)
      case "gridExport": (category, channel, direction) = ("meter", "grid", .outbound)
      case "batteryCharge": (category, channel, direction) = ("battery", "ac", .inbound)
      case "batteryDischarge": (category, channel, direction) = ("battery", "ac", .outbound)
      case "homeLoad": (category, channel, direction) = ("distribution", "load", .inbound)
      case "evCharge": (category, channel, direction) = ("charger", "supply", .inbound)
      case "solar": (category, channel, direction) = ("inverter", "generation", .outbound)
      default: throw DataError.invalidReading
      }
      let value = sqlite3_column_double(row, 5)
      let sample = try Observation(
        point: MeasurementPoint(device: Device(id: id, category: category), channel: channel),
        direction: direction, startUTC: sqlite3_column_int64(row, 3),
        quantity: field(4) == "W"
          ? .power(watts: value) : .energy(wh: value, seconds: sqlite3_column_int64(row, 6)),
        origin: quality)
      let reading = try Reading(source: Source(field(0), id: id), observation: sample)
      try record(reading, correlation: correlation, acknowledged: sqlite3_column_int(row, 7) == 0)
    }
  }
}
