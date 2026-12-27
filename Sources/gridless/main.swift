import CommandAPI
import Dispatcher
import Foundation
import GridLessCredentials
import GridLessStorage
import PluginAPI

let fm = FileManager.default
do {
  let root = try fm.url(
    for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true
  )
  .appendingPathComponent("GridLess")
  let db = root.appendingPathComponent("GridLess.sqlite")
  let args = Array(CommandLine.arguments.dropFirst())
  switch args {
  case ["plugins"]:
    let registry = try Integrations.registry(root: root)
    for name in registry.names {
      print(name, registry.commands(for: name).joined(separator: ", "))
    }
  case ["init"]:
    try fm.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    _ = try Store(at: db)
    print("Database ready at \(db.path)")
  case ["backup"]:
    let drive = fm.homeDirectoryForCurrentUser.appendingPathComponent(
      "Library/Mobile Documents/com~apple~CloudDocs")
    guard fm.fileExists(atPath: drive.path) else { throw CocoaError(.fileNoSuchFile) }
    let file = try Store.backup(from: db, to: drive.appendingPathComponent("GridLess/Backups"))
    print("Snapshot saved to \(file.path). Check Finder for upload status.")
  case [], ["--help"], ["help"]:
    print("gridless init | backup | plugins")
    print("gridless <plugin> <command> [options]")
    print("gridless <plugin> --help")
  default:
    try await Integrations.registry(root: root).run(args, root: root, db: db)
  }
} catch {
  let message: String
  switch error {
  case let failure as any CommandFailure: message = failure.message
  case is MonthlyAllowance.Exhausted: message = "Monthly site read limit reached. No request sent."
  case let waiting as ManualRequest.CoolingDown:
    message =
      "Next provider request available at "
      + Date(timeIntervalSince1970: Double(waiting.until)).formatted(
        date: .abbreviated, time: .standard)
  case ProviderError.http(429, _): message = "Rate limited. No retry attempted."
  case ProviderError.http(401, _):
    message = "Authentication failed (401). Check the selected plugin's credentials."
  case ProviderError.http(let status, _):
    message = "Provider returned HTTP \(status). No retry attempted."
  case ProviderError.invalidInput: message = "Check the plugin inputs and credentials."
  case is CredentialError: message = "Check login Keychain access and setup."
  case is ProviderError, is DecodingError:
    message = "Request or data validation failed. No retry attempted."
  default: message = "Check local storage and file access."
  }
  FileHandle.standardError.write(Data("GridLess: \(message)\n".utf8))
  exit(error is RoutingError ? 64 : 1)
}
