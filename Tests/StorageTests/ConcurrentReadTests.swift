import Foundation
import GridLessCore
import Testing

@testable import GridLessStorage

@Test func dashboardSnapshotDoesNotBlockWriter() async throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  let url = folder.appendingPathComponent("test.sqlite")
  let writer = try Store(at: url)
  let source = try Source("test", id: UUID())
  let reader = try Connection(url, create: false)
  try reader.run("BEGIN")
  defer { try? reader.run("ROLLBACK") }
  func count() throws -> Int {
    var result = 0
    try reader.run("SELECT source FROM attempts") { _ in result += 1 }
    return result
  }
  #expect(try count() == 0)
  #expect(try await writer.reserveRequest(for: source, at: 100, cooldown: 30))
  #expect(try count() == 0)
  #expect(try await writer.nextAttempt(for: source) == 130)
}

@Test func dashboardCanReopenAfterWriterCloses() throws {
  let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? FileManager.default.removeItem(at: folder) }
  let url = folder.appendingPathComponent("test.sqlite")
  _ = try Store(at: url)
  _ = try Store(readOnly: url)
}
