import Foundation

/// Optional native plugin capability. Discovery reads only static metadata.
public protocol ConfigurablePlugin: Plugin {
  static var preferences: PluginPreferences { get }
  /// Validate before the host writes either preferences or Keychain items.
  static func validate(_ draft: [String: String], previous: [String: String]) throws
}

/// A UI-neutral description. Credential fields are excluded from defaults even when visible.
public struct PluginPreferences: Sendable, Codable {
  public struct Field: Sendable, Codable {
    public enum Kind: String, Codable, Sendable { case text, toggle, credential, password }
    public let key: String
    public let label: String
    public let kind: Kind
    public init(_ key: String, _ label: String, _ kind: Kind = .text) {
      self.key = key
      self.label = label
      self.kind = kind
    }
  }
  public let title: String
  public let help: String
  public let fields: [Field]
  public init(_ title: String, help: String, fields: [Field]) {
    self.title = title
    self.help = help
    self.fields = fields
  }

  /// Unknown keys are discarded. A duplicate key fails closed.
  public func split(_ draft: [String: String]) throws -> (
    settings: [String: String], secrets: [String: String]
  ) {
    var settings = [String: String]()
    var secrets = [String: String]()
    guard Set(fields.map(\.key)).count == fields.count else { throw ProviderError.invalidInput }
    for field in fields {
      guard let value = draft[field.key], !value.isEmpty else { continue }
      switch field.kind {
      case .password, .credential: secrets[field.key] = value
      case .text, .toggle: settings[field.key] = value
      }
    }
    return (settings, secrets)
  }
}
