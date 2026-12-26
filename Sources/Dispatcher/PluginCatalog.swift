import PluginAPI

/// Build-time registration without starting a session or loading credentials.
public struct PluginCatalog: Sendable {
  private var types: [String: any Plugin.Type] = [:]

  /// Each discriminator belongs to exactly one implementation.
  public init(_ plugins: [any Plugin.Type]) throws {
    for plugin in plugins {
      guard types[plugin.discriminator] == nil else { throw DispatchFailure.duplicate }
      types[plugin.discriminator] = plugin
    }
  }

  func contains(_ plugin: any Plugin.Type) -> Bool {
    types[plugin.discriminator] == plugin
  }

  /// Supported operations by stable plugin name.
  public var capabilities: [String: [String]] {
    types.mapValues { plugin in
      var operations = [String]()
      if plugin is any PullPlugin.Type { operations.append("pull") }
      if plugin is any PollPlugin.Type { operations.append("poll") }
      if plugin is any WatchPlugin.Type { operations.append("watch") }
      if plugin is any TariffPlugin.Type { operations.append("tariffs") }
      return operations
    }
  }
}
