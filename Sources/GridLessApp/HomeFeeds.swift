import CommandAPI
import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage
import OctopusCommands
import PluginAPI
import TeslaCommands
import WeatherPlugin

/// Composition root for optional data sources. Screens never handle API keys.
enum HomeFeeds {
  static var directory: URL {
    URL.applicationSupportDirectory.appendingPathComponent("GridLess")
  }
  static var database: URL { directory.appendingPathComponent("GridLess.sqlite") }

  static func householdRates(for provider: String) -> (any HouseholdRates.Type)? {
    let plugin = OctopusCommands.provider
    return plugin.discriminator == provider ? plugin as? any HouseholdRates.Type : nil
  }

  static let siteProvider = TeslaCommands.provider.discriminator

  static func today() async throws { try await runSite(["today"]) }

  static func sampleSite(charger: Bool = false) async throws {
    try await runSite(["sample", charger ? "charger" : "live"])
  }

  static func siteHistory(day: Date, nextMissing: Bool = false) async throws {
    try await runSite(["history", day.uk("yyyy-MM-dd")] + (nextMissing ? ["--next-missing"] : []))
  }

  static func backfillSite(day: Date) async throws {
    try await runSite(["history", day.uk("yyyy-MM-dd"), "--if-missing"])
  }

  private static func runSite(_ arguments: [String]) async throws {
    let commands = try CommandRegistry([TeslaCommands.self])
    try await commands.run(
      [siteProvider] + arguments, root: directory, db: database, interactiveOutput: false)
  }

  static func recentMeters() async throws {
    let commands = try CommandRegistry([OctopusCommands.self])
    try await commands.run(
      [OctopusCommands.provider.discriminator, "recent"], root: directory, db: database,
      interactiveOutput: false)
  }

  enum Selection: String, CaseIterable {
    case both, power, heating, neither

    var feeds: [Feed] {
      switch self {
      case .both: [.power, .heating]
      case .power: [.power]
      case .heating: [.heating]
      case .neither: []
      }
    }
  }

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

  /// Assign a local source per selected place. No location name or coordinates in the ledger.
  @MainActor static func weatherSource(for place: Weather.Place) throws -> Source {
    let defaults = UserDefaults.standard
    let key = "weatherSource." + place.id
    let id = defaults.string(forKey: key).flatMap(UUID.init(uuidString:)) ?? UUID()
    defaults.set(id.uuidString, forKey: key)
    return try Source(Weather.discriminator, id: id)
  }

  static func recordWeather(_ report: Weather.Report, source: Source) async throws {
    let sample = try report.outdoorTemperature(deviceID: source.id)
    let store = try Store(at: database)
    try await store.commit([Reading(source: source, observation: sample)])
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
