import Dispatcher
import GridLessCredentials
import GridLessStorage
import LocalEnergyPlugin
import PluginAPI
import SwiftUI

import struct GridLessCore.Reading
import struct GridLessCore.Source

/// Separate tasks ensure one unavailable device cannot stall another feed.
@MainActor @Observable
final class LocalFeeds {
  var site: SiteSnapshot?
  var connector: WallConnector.Vitals?
  var connectorTime = Date.distantPast
  var siteStatus = "Off"
  var chargerStatus = "Off"
  private var gateway: Task<Void, Never>?
  private var charger: Task<Void, Never>?

  struct Settings: Codable {
    var address = ""
    var fingerprint = ""
    var charger = ""
    var id = UUID()
    var singlePhase = false
  }
  let plugins: [any ConfigurablePlugin.Type] = [Powerwall.self, WallConnector.self]
  private var configurations = [String: PluginSettings]()
  var singlePhase: Bool { configuration(WallConnector.self).values["singlePhase"] == "true" }
  var hasCharger: Bool { configuration(WallConnector.self).values["address"] != nil }

  init() {
    let legacy =
      UserDefaults.standard.data(forKey: "localFeeds").flatMap {
        try? JSONDecoder().decode(Settings.self, from: $0)
      } ?? Settings()
    for plugin in plugins {
      var fallback = PluginSettings(id: legacy.id)
      if plugin.discriminator == Powerwall.discriminator && !legacy.address.isEmpty {
        fallback.values = ["address": legacy.address, "fingerprint": legacy.fingerprint]
      } else if plugin.discriminator == WallConnector.discriminator && !legacy.charger.isEmpty {
        fallback.values = ["address": legacy.charger, "singlePhase": String(legacy.singlePhase)]
      }
      apply(plugin, PluginSettings.load(plugin) ?? fallback)
    }
  }

  func configuration(_ plugin: any ConfigurablePlugin.Type) -> PluginSettings {
    configurations[plugin.discriminator] ?? PluginSettings()
  }

  func status(_ plugin: any ConfigurablePlugin.Type) -> String {
    plugin.discriminator == Powerwall.discriminator ? siteStatus : chargerStatus
  }

  func apply(_ plugin: any ConfigurablePlugin.Type, _ config: PluginSettings) {
    configurations[plugin.discriminator] = config
    let address = config.values["address"] ?? ""
    if plugin.discriminator == WallConnector.discriminator {
      charger?.cancel()
      connector = nil
      chargerStatus = address.isEmpty ? "Off" : "Connecting…"
      guard !address.isEmpty else { return }
      charger = Task {
        do {
          let plugin = try WallConnector(endpoint: LocalEndpoint(address: address))
          let dispatcher = try makeDispatcher()
          let source = try await dispatcher.register(plugin, id: config.id)
          try await dispatcher.transient(
            source, using: WallConnector.self, readSample: { try await $0.read() },
            receive: { value in
              await self.update(value)
            })
        } catch {
          guard !Task.isCancelled else { return }
          connector = nil
          chargerStatus = "Unavailable · verify local address"
        }
      }
    }
    if plugin.discriminator == Powerwall.discriminator {
      gateway?.cancel()
      site = nil
      siteStatus = address.isEmpty ? "Off" : "Connecting…"
      guard !address.isEmpty else { return }
      gateway = Task {
        do {
          let endpoint = try LocalEndpoint(
            address: address, fingerprint: config.values["fingerprint"] ?? "")
          let key = Keychain(source: try Source(Powerwall.discriminator, id: config.id))
          let plugin = Powerwall(endpoint: endpoint, id: config.id) {
            guard let bytes = Data(base64Encoded: try await key.read()) else {
              throw CredentialError.invalid
            }
            if let fields = try? JSONDecoder().decode([String: String].self, from: bytes),
              let email = fields["email"], let password = fields["password"]
            {
              return (email, password)
            }
            let pair = try JSONDecoder().decode([String].self, from: bytes)
            guard pair.count == 2 else { throw CredentialError.invalid }
            return (pair[0], pair[1])
          }
          let dispatcher = try makeDispatcher()
          let source = try await dispatcher.register(plugin, id: config.id)
          try await dispatcher.transient(
            source, using: Powerwall.self, readSample: { try await $0.poll() },
            receive: { values in
              await self.update(values.map { Reading(source: source, observation: $0) })
            })
        } catch {
          guard !Task.isCancelled else { return }
          site = nil
          siteStatus = "Unavailable · verify address, certificate and login"
        }
      }
    }
  }

  private func makeDispatcher() throws -> Dispatcher {
    try Dispatcher(
      catalog: PluginCatalog([Powerwall.self, WallConnector.self]),
      sink: Store(readOnly: HomeFeeds.database))
  }

  private func update(_ value: WallConnector.Vitals) {
    guard !Task.isCancelled else { return }
    connector = value
    connectorTime = Date()
    chargerStatus = value.connected ? "Plugged in" : "Unplugged"
  }

  private func update(_ readings: [Reading]) {
    guard !Task.isCancelled else { return }
    site = SiteSnapshot(readings)
    siteStatus = "Local · " + Date().uk("HH:mm:ss")
  }
}
