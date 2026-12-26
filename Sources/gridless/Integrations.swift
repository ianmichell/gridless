import Dispatcher
import Foundation
import GridLessCore
import GridLessCredentials
import OctopusPlugin
import TeslaPlugin

/// Production composition root. Only source aliases are captured in credential lookups.
enum Integrations {
  static func catalog() throws -> PluginCatalog {
    try PluginCatalog([Octopus.self, Tesla.self])
  }

  static func connectMeter(meter: OctopusSample, scope: Octopus.Scope, to dispatcher: Dispatcher)
    async throws -> Source
  {
    let id = meter.id
    let keychain = Keychain(source: try meter.source)
    let plugin = try Octopus(
      point: meter.point, direction: meter.direction, scope: scope,
      mpan: meter.mpan, serial: meter.serial, apiKey: { try await keychain.read() })
    return try await dispatcher.register(plugin, id: id)
  }

  static func connectSite(id: UUID, site: UInt64, to dispatcher: Dispatcher) async throws -> Source
  {
    let keychain = Keychain(source: try Source(Tesla.discriminator, id: id))
    let plugin = try Tesla(
      point: MeasurementPoint(device: Device(id: id, category: "distribution"), channel: "load"),
      site: site, token: { try await keychain.read() })
    return try await dispatcher.register(plugin, id: id)
  }
}
