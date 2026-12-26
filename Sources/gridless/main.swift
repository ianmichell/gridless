import Foundation
import GridLessCredentials
import GridLessStorage
import PluginAPI

let fm = FileManager.default
let root = try fm.url(
  for: .applicationSupportDirectory, in: .userDomainMask,
  appropriateFor: nil, create: true
).appendingPathComponent("GridLess")
let db = root.appendingPathComponent("GridLess.sqlite")
do {
  let catalog = try Integrations.catalog()
  switch Array(CommandLine.arguments.dropFirst()) {
  case ["setup", "octopus"], ["sample", "octopus"], ["summary"]:
    try fm.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let file = root.appendingPathComponent("Octopus.plist")
    if CommandLine.arguments[1] == "setup" {
      try await OctopusSample.setup(at: file)
    } else {
      let config = try OctopusSample.load(file)
      try await config.report(store: Store(at: db), live: CommandLine.arguments[1] == "sample")
    }
  case ["plugins"]:
    for (name, operations) in catalog.capabilities.sorted(by: { $0.key < $1.key }) {
      print(name, operations.joined(separator: ", "))
    }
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
    print("Usage: gridless init | backup | plugins | setup octopus | sample octopus | summary")
    exit(64)
  }
} catch {
  let message: String
  switch error {
  case SampleError.cooldown: message = "Sample attempts are limited to one per 15 minutes."
  case SampleError.setupRequired: message = "Run gridless setup octopus first."
  case ProviderError.http(429, _):
    message = "Rate limited. Stop testing and wait before trying again."
  case ProviderError.http(let status, _):
    message = "Provider returned HTTP \(status). No retry attempted."
  case ProviderError.invalidInput:
    message = "Check the terminal, import meter details and credentials."
  case is CredentialError: message = "Check login Keychain access and setup."
  case is ProviderError, is DecodingError:
    message = "Request or data validation failed. No retry attempted."
  default: message = "Check local storage and file access."
  }
  FileHandle.standardError.write(Data("GridLess: \(message)\n".utf8))
  exit(1)
}
