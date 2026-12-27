import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage
import PluginAPI

/// A locally trusted executable. Discovery reads metadata only.
struct InstalledPlugin: PollPlugin {
  static let discriminator = "external"
  private struct Manifest: Decodable {
    let version: Int
    let name: String
    let targets: [SampleTarget]?
    let analysis: [String]?
  }
  private let manifest: Manifest
  private let executable: URL
  private var selected: SampleTarget?
  var name: String { manifest.name }
  var targets: [SampleTarget] { manifest.targets ?? [] }
  var commands: [String: String] {
    var result = [String: String]()
    for command in manifest.analysis ?? [] { result[command] = "YYYY-MM-DD" }
    if !targets.isEmpty { result["sample"] = "" }
    return result
  }

  static func discover(in directory: URL) throws -> [Self] {
    let fm = FileManager.default
    guard fm.fileExists(atPath: directory.path) else { return [] }
    let folders = try fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    return try folders.filter { $0.pathExtension == "gridless" }.map { folder in
      let file = folder.appendingPathComponent("plugin.json")
      let tool = folder.appendingPathComponent("run")
      let reserved = ["help", "plugins", "backup", "init", "sample"]
      func valid(_ word: String) -> Bool {
        word.first?.isLowercase == true && !reserved.contains(word)
          && (try? Source(word, id: UUID())) != nil
      }
      guard
        try [folder, file, tool].allSatisfy({
          try $0.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false
        }),
        fm.isExecutableFile(atPath: tool.path),
        let manifest = try? JSONDecoder().decode(Manifest.self, from: Data(contentsOf: file)),
        manifest.version == 1, valid(manifest.name),
        folder.lastPathComponent == manifest.name + ".gridless",
        (manifest.analysis ?? []).allSatisfy(valid),
        manifest.analysis?.isEmpty == false || manifest.targets?.isEmpty == false
      else { throw RoutingError.invalidRegistration }
      return Self(manifest: manifest, executable: tool)
    }
  }

  func run(_ words: [String], context: CommandContext) async throws {
    if let target = context.sampleTarget {
      guard words == ["sample"] else { throw RoutingError.invalidTarget }
      // Keep connection identity outside the replaceable executable bundle.
      let file = context.root.appendingPathComponent("source-\(name)-\(target.rawValue).json")
      if !FileManager.default.fileExists(atPath: file.path) {
        try JSONEncoder().encode(UUID()).write(to: file, options: .withoutOverwriting)
      }
      let id = try JSONDecoder().decode(UUID.self, from: Data(contentsOf: file))
      var instance = self
      instance.selected = target
      let store = try Store(at: context.database)
      let dispatcher = try Dispatcher(catalog: context.catalog, sink: store, concurrency: 1)
      let source = try await dispatcher.register(instance, id: id, as: name)
      let rows = try await ManualRequest.run(for: source, budget: store) {
        try await dispatcher.pollOnce(source)
      }
      print("Received \(rows.count) observations.")
      return
    }
    guard words.count == 2, let start = try? GridWeek.anchor(words[1]) else {
      throw RoutingError.unknownCommand
    }
    let rows = try await Store(at: context.database).measurements().filter {
      (start..<(start + 86400)).contains($0.observation.startUTC)
    }
    let result = try await execute(words, input: JSONEncoder().encode(rows))
    let text = try JSONDecoder().decode(String.self, from: result)
    guard !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else {
      throw ProviderError.invalidPage
    }
    print(text)
  }

  func poll() async throws -> [Observation] {
    guard let selected else { throw RoutingError.invalidTarget }
    let output = try await execute(["sample", selected.rawValue], input: Data())
    let rows = try JSONDecoder().decode([Observation].self, from: output)
    let direction: FlowDirection =
      selected == .live ? .net : selected == .export ? .outbound : .inbound
    guard !rows.isEmpty, rows.count <= 512, rows.allSatisfy({ $0.direction == direction }) else {
      throw ProviderError.invalidPage
    }
    return rows
  }

  /// Anonymous files keep input off argv and avoid deadlocks on full subprocess pipes.
  private func execute(_ arguments: [String], input: Data) async throws -> Data {
    func scratch() throws -> FileHandle {
      let fm = FileManager.default
      let url = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      try Data().write(to: url, options: .withoutOverwriting)
      let handle = try FileHandle(forUpdating: url)
      try fm.removeItem(at: url)
      return handle
    }
    let stdin = try scratch()
    let stdout = try scratch()
    try stdin.write(contentsOf: input)
    try stdin.seek(toOffset: 0)
    let process = Process()
    process.executableURL = executable
    process.arguments = arguments
    process.environment = ["PATH": "/usr/bin:/bin"]
    process.standardInput = stdin
    process.standardOutput = stdout
    process.standardError = FileHandle.nullDevice
    try Task.checkCancellation()
    try process.run()
    let clock = ContinuousClock()
    let deadline = clock.now.advanced(by: .seconds(60))
    do {
      while process.isRunning {
        guard clock.now < deadline, try stdout.offset() <= 1_048_576 else {
          throw ProviderError.invalidPage
        }
        try await Task.sleep(for: .milliseconds(25))
      }
    } catch {
      if process.isRunning { process.terminate() }
      throw error
    }
    guard process.terminationStatus == 0, try stdout.seekToEnd() <= 1_048_576 else {
      throw ProviderError.invalidPage
    }
    try stdout.seek(toOffset: 0)
    return try stdout.readToEnd() ?? Data()
  }
}
