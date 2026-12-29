import Dispatcher
import GridLessCredentials
import GridLessStorage
import LocalEnergyPlugin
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
  var settings =
    UserDefaults.standard.data(forKey: "localFeeds").flatMap {
      try? JSONDecoder().decode(Settings.self, from: $0)
    } ?? Settings()

  init() { start(settings) }

  func start(_ config: Settings, credentials: [String]? = nil) {
    charger?.cancel()
    gateway?.cancel()
    site = nil
    connector = nil
    settings = config
    UserDefaults.standard.set(try? JSONEncoder().encode(config), forKey: "localFeeds")
    siteStatus = config.address.isEmpty ? "Off" : "Connecting…"
    chargerStatus = config.charger.isEmpty ? "Off" : "Connecting…"
    if !config.charger.isEmpty {
      charger = Task {
        do {
          let plugin = try WallConnector(endpoint: LocalEndpoint(address: config.charger))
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
    if !config.address.isEmpty {
      gateway = Task {
        do {
          let endpoint = try LocalEndpoint(address: config.address, fingerprint: config.fingerprint)
          let key = Keychain(source: try Source(Powerwall.discriminator, id: config.id))
          if let credentials {
            try await key.save(JSONEncoder().encode(credentials).base64EncodedString())
          }
          let plugin = Powerwall(endpoint: endpoint, id: config.id) {
            guard let bytes = Data(base64Encoded: try await key.read()) else {
              throw CredentialError.invalid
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

struct LocalFeedSettings: View {
  let feeds: LocalFeeds
  @State private var draft: LocalFeeds.Settings
  @State private var email = ""
  @State private var password = ""
  @State private var error: String?

  init(feeds: LocalFeeds) {
    self.feeds = feeds
    _draft = State(initialValue: feeds.settings)
  }

  var body: some View {
    DisclosureGroup("Local feeds · 10 seconds") {
      VStack(alignment: .leading, spacing: 10) {
        Text("Wall Connector · " + feeds.chargerStatus).font(.headline)
        TextField("Charger private IPv4 address", text: $draft.charger)
        Toggle(
          "Estimate charging power from single-phase voltage and current", isOn: $draft.singlePhase)
        Text("Powerwall · " + feeds.siteStatus).font(.headline)
        TextField("Gateway private IPv4 address", text: $draft.address)
        TextField(
          "Verified certificate SHA-256 fingerprint (64 hex digits)", text: $draft.fingerprint)
        TextField("Gateway customer email", text: $email)
        SecureField("Local customer password · leave blank to reuse Keychain", text: $password)
        Text(
          "Use a trusted LAN. Charger data uses HTTP. Gateway credentials are sent only over pinned HTTPS. Leave an address blank to disable that feed."
        ).font(.caption)
        if let error { Text(error).foregroundStyle(Palette.amber) }
        Button("Apply local feeds") {
          error = nil
          do {
            if !draft.charger.isEmpty { _ = try LocalEndpoint(address: draft.charger) }
            if !draft.address.isEmpty {
              _ = try LocalEndpoint(address: draft.address, fingerprint: draft.fingerprint)
              if draft.fingerprint != feeds.settings.fingerprint
                || draft.address != feeds.settings.address
              {
                guard !password.isEmpty else {
                  error = "Enter the local credentials for this gateway."
                  return
                }
                draft.id = UUID()
              }
              if !password.isEmpty && email.isEmpty {
                error = "Enter the customer email."
                return
              }
            }
            feeds.start(draft, credentials: password.isEmpty ? nil : [email, password])
            password = ""
            email = ""
          } catch { self.error = "Check the local addresses and certificate fingerprint." }
        }
      }.padding(.top, 10)
    }.padding(16).panel()
  }
}
