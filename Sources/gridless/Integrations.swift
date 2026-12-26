import CommandAPI
import Foundation
import OctopusCommands
import TeslaCommands

/// The only point where the host selects concrete provider packages.
enum Integrations {
  static func registry(root: URL) throws -> CommandRegistry {
    try CommandRegistry(
      [OctopusCommands.self, TeslaCommands.self], directory: root.appendingPathComponent("Plugins"))
  }
}
