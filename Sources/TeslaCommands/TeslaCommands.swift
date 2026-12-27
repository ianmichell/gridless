import CommandAPI
import Dispatcher
import Foundation
import GridLessCore
import GridLessCredentials
import GridLessStorage
import PluginAPI
import TeslaPlugin

/// Read-only EU energy site. The access token is supplied by the user and never encoded.
public enum TeslaCommands: CommandPlugin {
  public static let provider: any Plugin.Type = Tesla.self
  public static let commands = ["setup": "", "sample": ""]
  public static let sampleTargets: [SampleTarget] = [.load, .live]

  private struct Connection: Codable {
    let id: UUID
    let site: UInt64
    var source: Source { get throws { try Source(Tesla.discriminator, id: id) } }
  }

  public static func run(_ args: [String], context: CommandContext) async throws {
    guard args == ["setup"] || args == ["sample"] else { throw RoutingError.unknownCommand }
    let file = context.root.appendingPathComponent("Tesla.plist")
    let saved =
      try FileManager.default.fileExists(atPath: file.path)
      ? PropertyListDecoder().decode(Connection.self, from: Data(contentsOf: file)) : nil
    if args == ["setup"] {
      guard let site = UInt64(try Terminal.prompt("EU energy site ID (hidden): ")), site > 0,
        saved == nil || saved?.site == site
      else { throw ProviderError.invalidInput }
      let config = saved ?? Connection(id: UUID(), site: site)
      let token = try Terminal.prompt("Read-only access token (hidden): ")
      guard !token.isEmpty, !token.contains(where: \.isWhitespace) else {
        throw ProviderError.invalidInput
      }
      try await Keychain(source: config.source).save(token)
      try PropertyListEncoder().encode(config).write(to: file, options: .atomic)
      print("Setup complete. No provider contacted.")
      return
    }
    guard let saved else { throw SetupRequired() }
    let keychain = try Keychain(source: saved.source)
    let point = try MeasurementPoint(
      device: Device(id: saved.id, category: "distribution"), channel: "load")
    let plugin = Tesla(
      point: point, site: saved.site, loadOnly: context.sampleTarget == .load,
      token: { try await keychain.read() })
    let store = try Store(at: context.database)
    let dispatcher = try Dispatcher(catalog: context.catalog, sink: store, concurrency: 1)
    let source = try await dispatcher.register(plugin, id: saved.id)
    let readings = try await ManualRequest.run(for: source, budget: store) {
      try await dispatcher.pollOnce(source)
    }
    guard context.interactiveOutput else { return }
    for reading in readings {
      print(
        Date(timeIntervalSince1970: Double(reading.startUTC)).ISO8601Format(),
        reading.point.channel, reading.quantity.value, reading.quantity.unit)
    }
  }

  private struct SetupRequired: CommandFailure {
    let message = "Run gridless tesla setup first."
  }
}
