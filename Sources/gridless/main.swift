import Foundation
import GridLessCore

let fm = FileManager.default
let root = try fm.url(
  for: .applicationSupportDirectory, in: .userDomainMask,
  appropriateFor: nil, create: true
).appendingPathComponent("GridLess")
let db = root.appendingPathComponent("GridLess.sqlite")
do {
  switch Array(CommandLine.arguments.dropFirst()) {
  case ["init"]:
    try fm.createDirectory(
      at: root, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    _ = try Store(at: db)
    print("Database ready at \(db.path)")
  case ["backup"]:
    let drive = fm.homeDirectoryForCurrentUser
      .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
    guard fm.fileExists(atPath: drive.path) else { throw CocoaError(.fileNoSuchFile) }
    let file = try Store.backup(from: db, to: drive.appendingPathComponent("GridLess/Backups"))
    print("Snapshot saved to \(file.path). Check Finder for upload status.")
  default:
    print("Usage: gridless init | backup")
    exit(64)
  }
} catch {
  FileHandle.standardError.write(
    Data("GridLess failed. Check database and iCloud Drive access. \(error)\n".utf8))
  exit(1)
}
