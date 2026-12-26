import Dispatcher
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
  case [], ["--help"], ["help"]: print(Commands.usage)
  default:
    try fm.createDirectory(
      at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    try await Commands.run(Array(CommandLine.arguments.dropFirst()), root: root, db: db)
  }
} catch {
  let message: String
  switch error {
  case SampleError.usage: message = Commands.usage
  case SampleError.duplicate: message = "Meter already configured. Run gridless meters."
  case SampleError.badAlias: message = "Use a short lowercase meter name with digits or hyphens."
  case SampleError.outsideWeek: message = "Choose a date listed by gridless chart."
  case SampleError.noTariff:
    message = "One verified tariff must cover the selected week. Check tariffs account."
  case SampleError.mismatch:
    message = "Supplier direction differs from setup. Collection stopped. Review the meter."
  case SampleError.badPaste:
    message = "Paste only the API key, without meter details, spaces or a colon."
  case ProviderError.http(401, _):
    message = "HTTP 401. Run gridless check octopus to compare the key offline."
  case let waiting as ManualRequest.CoolingDown:
    message =
      "Next provider request available at "
      + Date(timeIntervalSince1970: Double(waiting.until)).formatted(
        date: .abbreviated, time: .standard)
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
