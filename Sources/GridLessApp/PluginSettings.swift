import GridLessCredentials
import PluginAPI
import SwiftUI

import struct GridLessCore.Source

/// The host owns persistence. Only explicitly declared public fields go to defaults.
struct PluginSettings: Codable {
  var id = UUID()
  var values: [String: String] = [:]

  static func key(_ plugin: any ConfigurablePlugin.Type) -> String {
    "plugin.settings." + plugin.discriminator
  }

  static func load(_ plugin: any ConfigurablePlugin.Type) -> Self? {
    UserDefaults.standard.data(forKey: key(plugin)).flatMap {
      try? JSONDecoder().decode(Self.self, from: $0)
    }
  }

  func save(_ plugin: any ConfigurablePlugin.Type, draft: [String: String]) async throws -> Self {
    try plugin.validate(draft, previous: values)
    let split = try plugin.preferences.split(draft)
    var result = self
    result.values = split.settings
    if !split.secrets.isEmpty {
      if result.values != values { result.id = UUID() }
      let keychain = Keychain(source: try Source(plugin.discriminator, id: result.id))
      try await keychain.save(JSONEncoder().encode(split.secrets).base64EncodedString())
    }
    UserDefaults.standard.set(try JSONEncoder().encode(result), forKey: Self.key(plugin))
    UserDefaults.standard.removeObject(forKey: Self.key(plugin) + ".draft")
    return result
  }
}

struct LocalFeedSettings: View {
  let feeds: LocalFeeds
  var body: some View {
    Form {
      ForEach(feeds.plugins.indices, id: \.self) { index in
        PluginSection(plugin: feeds.plugins[index], feeds: feeds)
      }
    }.formStyle(.grouped).frame(height: 560).navigationTitle("Plugin settings")
  }
}

private struct PluginSection: View {
  let plugin: any ConfigurablePlugin.Type
  let feeds: LocalFeeds
  @State private var draft = [String: String]()
  @State private var error: String?
  @State private var saving = false

  var body: some View {
    Section {
      ForEach(plugin.preferences.fields, id: \.key) { field in
        let binding = Binding(get: { draft[field.key] ?? "" }, set: { draft[field.key] = $0 })
        switch field.kind {
        case .text, .credential: TextField(field.label, text: binding)
        case .password: SecureField(field.label, text: binding)
        case .toggle:
          Toggle(
            field.label,
            isOn: Binding(
              get: { binding.wrappedValue == "true" }, set: { binding.wrappedValue = String($0) }))
        }
      }
      Text(plugin.preferences.help).font(.caption).foregroundStyle(.secondary)
      if let error { Text(error).foregroundStyle(.red) }
      Button("Apply " + plugin.preferences.title) {
        saving = true
        error = nil
        Task {
          defer { saving = false }
          do {
            let saved = try await feeds.configuration(plugin).save(plugin, draft: draft)
            draft = saved.values
            feeds.apply(plugin, saved)
          } catch {
            self.error =
              (error as? LocalizedError)?.errorDescription
              ?? "Check the address, fingerprint and Keychain access."
          }
        }
      }.disabled(saving)
    } header: {
      Text(plugin.preferences.title + " · " + feeds.status(plugin))
    }
    .onAppear {
      draft =
        UserDefaults.standard.dictionary(forKey: PluginSettings.key(plugin) + ".draft")
        as? [String: String] ?? feeds.configuration(plugin).values
    }
    .onDisappear { draft = [:] }
  }
}
