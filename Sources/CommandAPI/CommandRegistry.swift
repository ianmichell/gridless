import Dispatcher
import Foundation
import GridLessCore
import PluginAPI

/// Host resources available to the command adapter. Transport plugins never see file paths.
public struct CommandContext: Sendable {
  public let root: URL
  public let database: URL
  public let interactiveOutput: Bool
  fileprivate let registry: CommandRegistry
  fileprivate let stack: Set<[String]>
  public var catalog: PluginCatalog { registry.catalog }
  public let sampleTarget: SampleTarget?

  /// Delegate through the same validation and routing as a top-level invocation.
  public func invoke(_ plugin: String, _ command: String, arguments: [String] = []) async throws {
    try await registry.dispatch(
      [plugin, command] + arguments, root: root, db: database, stack: stack,
      interactiveOutput: interactiveOutput)
  }
}

/// Shared sampling vocabulary. Adapters advertise only the targets they support.
public enum SampleTarget: String, Sendable, Codable {
  case `import`, `export`, load, live, charger
}

extension CommandPlugin {
  public static var sampleTargets: [SampleTarget] { [] }
}

/// A plugin's CLI companion owns argument validation, presentation and sample policy.
public protocol CommandPlugin: Sendable {
  static var sampleTargets: [SampleTarget] { get }
  static var provider: any Plugin.Type { get }
  /// Command name to argument synopsis. The registry generates help from these entries.
  static var commands: [String: String] { get }
  static func run(_ args: [String], context: CommandContext) async throws
}

/// Errors safe to display at the terminal without printing raw provider responses.
public protocol CommandFailure: Error {
  var message: String { get }
}

public enum RoutingError: CommandFailure, Equatable {
  case cycle, invalidTarget, unknownPlugin, unknownCommand, invalidRegistration
  public var message: String {
    switch self {
    case .cycle: "Recursive command delegation stopped."
    case .invalidTarget: "Choose a supported sample target. Run gridless <plugin> --help."
    case .unknownPlugin: "Unknown plugin. Run gridless plugins."
    case .unknownCommand: "Unknown command. Run gridless <plugin> --help."
    case .invalidRegistration: "Invalid plugin command registration."
    }
  }
}

/// One registration supplies both the CLI router and the runtime dispatch catalog.
public struct CommandRegistry: Sendable {
  private struct Entry: Sendable {
    let commands: [String: String]
    let sampleTargets: [SampleTarget]
    let run: @Sendable ([String], CommandContext) async throws -> Void
  }
  private let plugins: [String: Entry]
  public let catalog: PluginCatalog

  public init(_ adapters: [any CommandPlugin.Type], directory: URL? = nil) throws {
    var registered = [String: Entry]()
    for adapter in adapters {
      let name = adapter.provider.discriminator
      guard !name.isEmpty, !["init", "backup", "plugins", "help", "--help"].contains(name),
        registered[name] == nil, !adapter.commands.isEmpty,
        (adapter.commands["sample"] == nil) == adapter.sampleTargets.isEmpty,
        adapter.commands.keys.allSatisfy({
          !$0.isEmpty && !["help", "--help"].contains($0) && !$0.contains(where: \.isWhitespace)
        })
      else { throw RoutingError.invalidRegistration }
      registered[name] = Entry(
        commands: adapter.commands, sampleTargets: adapter.sampleTargets, run: adapter.run)
    }
    var runtime = try PluginCatalog(adapters.map { $0.provider })
    if let directory {
      for plugin in try InstalledPlugin.discover(in: directory) {
        let name = plugin.name
        guard registered[name] == nil else { throw RoutingError.invalidRegistration }
        registered[name] = Entry(
          commands: plugin.commands, sampleTargets: plugin.targets, run: plugin.run)
        if !plugin.targets.isEmpty { try runtime.register(InstalledPlugin.self, as: name) }
      }
    }
    plugins = registered
    catalog = runtime
  }

  public var names: [String] { plugins.keys.sorted() }
  public func commands(for name: String) -> [String] {
    plugins[name]?.commands.keys.sorted() ?? []
  }

  public func run(_ args: [String], root: URL, db: URL, interactiveOutput: Bool = true) async throws
  {
    try await dispatch(args, root: root, db: db, stack: [], interactiveOutput: interactiveOutput)
  }

  fileprivate func dispatch(
    _ args: [String], root: URL, db: URL, stack: Set<[String]>, interactiveOutput: Bool
  ) async throws {
    guard !stack.contains(args), stack.count < 16 else { throw RoutingError.cycle }
    guard let name = args.first, let adapter = plugins[name] else {
      throw RoutingError.unknownPlugin
    }
    var words = Array(args.dropFirst())
    guard let command = words.first, !["help", "--help"].contains(command) else {
      for key in commands(for: name) {
        let targets =
          key == "sample"
          ? "<" + adapter.sampleTargets.map(\.rawValue).joined(separator: "|") + "> " : ""
        print("gridless \(name) \(key) \(targets)\(adapter.commands[key] ?? "")")
      }
      return
    }
    guard adapter.commands[command] != nil else { throw RoutingError.unknownCommand }
    var target: SampleTarget?
    if command == "sample" {
      guard words.count > 1, let selected = SampleTarget(rawValue: words[1]),
        adapter.sampleTargets.contains(selected)
      else { throw RoutingError.invalidTarget }
      target = selected
      words.remove(at: 1)
    }
    try FileManager.default.createDirectory(
      at: root, withIntermediateDirectories: true,
      attributes: [.posixPermissions: 0o700])
    try await adapter.run(
      words,
      CommandContext(
        root: root, database: db, interactiveOutput: interactiveOutput, registry: self,
        stack: stack.union([args]), sampleTarget: target))
  }
}
