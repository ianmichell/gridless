import CommandAPI
import Dispatcher
import Foundation
import GridLessStorage
import OctopusCommands
import WeatherPlugin

/// Composition root for optional data sources. Screens never handle API keys.
enum HomeFeeds {
  static var directory: URL {
    URL.applicationSupportDirectory.appendingPathComponent("GridLess")
  }
  static var database: URL { directory.appendingPathComponent("GridLess.sqlite") }

  enum Feed: String {
    case power = "Grid demand"
    case heating = "Heating"
  }

  static func refresh(_ feed: Feed) async throws {
    let commands = try CommandRegistry([OctopusCommands.self])
    let args = feed == .power ? ["sample", "live"] : ["cosy", "status"]
    try await commands.run(
      [OctopusCommands.provider.discriminator] + args, root: directory, db: database,
      interactiveOutput: false)
  }

  static func weather<T: Sendable>(_ operation: @Sendable (Weather) async throws -> T) async throws
    -> T
  {
    let store = try Store(readOnly: database)
    let dispatcher = try Dispatcher(
      catalog: PluginCatalog([Weather.self]), sink: store, concurrency: 1)
    let source = try await dispatcher.register(Weather(), id: UUID())
    return try await dispatcher.read(source, using: Weather.self, operation: operation)
  }
}

extension Weather.Place {
  static var file: URL { HomeFeeds.directory.appendingPathComponent("Weather.plist") }
  static var saved: Weather.Place? {
    guard let bytes = try? Data(contentsOf: file) else { return nil }
    return try? PropertyListDecoder().decode(Self.self, from: bytes)
  }
}
