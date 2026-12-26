import CommandAPI
import Foundation
import GridLessCore
import GridLessStorage
import OctopusCommands
import PluginAPI
import TeslaCommands
import Testing

private struct Coordinator: Plugin, CommandPlugin {
  static let discriminator = "coordinator"
  static let provider: any Plugin.Type = Coordinator.self
  static let commands = ["both": "", "loop": ""]
  static func run(_ args: [String], context: CommandContext) async throws {
    if args == ["loop"] {
      try await context.invoke(discriminator, "loop")
      return
    }
    try await context.invoke("example", "sample", arguments: ["import"])
    try await context.invoke("example", "analyse", arguments: ["1970-01-01"])
  }
}

@Test func invalidRoutesDoNotAccessStorage() async throws {
  let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  let registry = try CommandRegistry([OctopusCommands.self, TeslaCommands.self])
  for args in [
    ["octopus", "sample"], ["octopus", "sample", "load"], ["tesla", "sample", "export"],
  ] {
    await #expect(throws: RoutingError.invalidTarget) {
      try await registry.run(args, root: root, db: root)
    }
  }
  await #expect(throws: RoutingError.unknownPlugin) {
    try await registry.run(["sample", "octopus"], root: root, db: root)
  }
  #expect(!FileManager.default.fileExists(atPath: root.path))
}

@Test func installedFeedAndAnalysisShareCanonicalObservations() async throws {
  let fm = FileManager.default
  let root = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(
    UUID().uuidString)
  let db = root.appendingPathComponent("test.sqlite")
  let folder = root.appendingPathComponent("example.gridless")
  try fm.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? fm.removeItem(at: root) }
  let manifest =
    #"{"name":"example","version":1,"targets":["import","export"],"analysis":["analyse"]}"#
  try Data(manifest.utf8).write(to: folder.appendingPathComponent("plugin.json"))
  let executable = folder.appendingPathComponent("run")
  let sample = try Observation(
    point: MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid"),
    direction: .inbound, startUTC: 100, quantity: .power(watts: 187))
  let json = String(decoding: try JSONEncoder().encode([sample]), as: UTF8.self)
  let script = """
    #!/bin/sh
    if [ "$1" = sample ]; then
      echo '\(json)'
    elif [ "$1" = analyse ] && [ "$2" = 1970-01-01 ]; then
      grep -q '"value":187' || exit 1
      echo '"received"'
    else
      exit 2
    fi
    """
  try Data(script.utf8).write(to: executable)
  try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
  let registry = try CommandRegistry([Coordinator.self], directory: root)
  #expect(registry.names == ["coordinator", "example"])
  try await registry.run(["coordinator", "both"], root: root, db: db)
  let store = try Store(at: db)
  let rows = try await store.measurements()
  #expect(rows.map(\.observation) == [sample])
  #expect(rows.first?.source.discriminator == "example")
  await #expect(throws: ProviderError.self) {
    try await registry.run(["example", "sample", "export"], root: root, db: db)
  }
  #expect(try await store.measurements() == rows)
  await #expect(throws: RoutingError.cycle) {
    try await registry.run(["coordinator", "loop"], root: root, db: db)
  }
  try fm.removeItem(at: folder)
  #expect(try CommandRegistry([], directory: root).names.isEmpty)
}

@Test func discoveryRejectsBuiltInShadowingWithoutExecutingTheBundle() throws {
  let fm = FileManager.default
  let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  let folder = root.appendingPathComponent("octopus.gridless")
  try fm.createDirectory(at: folder, withIntermediateDirectories: true)
  defer { try? fm.removeItem(at: root) }
  let manifest = #"{"version":1,"name":"octopus","analysis":["predict"]}"#
  try Data(manifest.utf8).write(to: folder.appendingPathComponent("plugin.json"))
  let executable = folder.appendingPathComponent("run")
  let marker = root.appendingPathComponent("executed")
  try Data("#!/bin/sh\ntouch '\(marker.path)'\n".utf8).write(to: executable)
  try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
  #expect(throws: RoutingError.invalidRegistration) {
    try CommandRegistry([OctopusCommands.self], directory: root)
  }
  #expect(!fm.fileExists(atPath: marker.path))
}
