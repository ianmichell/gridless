import Foundation
import PluginAPI

extension Powerwall: ConfigurablePlugin {
  public static let preferences = PluginPreferences(
    "Powerwall",
    help:
      "Use the local gateway customer password. Leave both login fields empty to reuse a saved login. Clear the IP to disconnect.",
    fields: [
      .init("address", "Gateway IP"), .init("fingerprint", "SHA-256 fingerprint"),
      .init("email", "Customer email", .credential), .init("password", "Local password", .password),
    ])

  public static func validate(_ draft: [String: String], previous: [String: String]) throws {
    let values = try preferences.split(draft)
    guard let address = values.settings["address"] else {
      if !values.secrets.isEmpty { throw PreferenceIssue.missingAddress }
      return
    }
    _ = try LocalEndpoint(address: address, fingerprint: values.settings["fingerprint"] ?? "")
    if values.settings != previous || !values.secrets.isEmpty {
      guard values.secrets.count == 2 else { throw PreferenceIssue.loginRequired }
    }
  }
}

extension WallConnector: ConfigurablePlugin {
  public static let preferences = PluginPreferences(
    "Wall Connector",
    help: "Optional. Use HTTP only on a trusted home network. Clear the IP to disconnect.",
    fields: [
      .init("address", "Charger IP"),
      .init("singlePhase", "Estimate single-phase charging power", .toggle),
    ])

  public static func validate(_ draft: [String: String], previous: [String: String]) throws {
    if let address = try preferences.split(draft).settings["address"] {
      _ = try LocalEndpoint(address: address)
    }
  }
}

private enum PreferenceIssue: LocalizedError {
  case missingAddress, loginRequired
  var errorDescription: String? {
    switch self {
    case .missingAddress: "Enter the gateway address first."
    case .loginRequired: "Enter both the customer email and local password for this gateway."
    }
  }
}
