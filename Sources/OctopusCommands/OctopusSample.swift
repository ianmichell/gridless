import CommandAPI
import Dispatcher
import Foundation
import GridLessCore
import GridLessCredentials
import GridLessStorage
import OctopusPlugin
import PluginAPI

/// One named meter configuration. Older configurations represent import. Only the API key lives in Keychain.
struct OctopusSample: Codable {
  /// Local spacing for manual operations. Server throttling takes precedence.
  static let minimumInterval: Int64 = 5
  let id: UUID
  let mpan: String
  let serial: String
  let dayUTC: Int64
  let configuredDirection: FlowDirection?
  var direction: FlowDirection { configuredDirection ?? .inbound }
  var label: String { direction == .inbound ? "import" : "export" }
  var source: Source { get throws { try Source(Octopus.discriminator, id: id) } }
  var point: MeasurementPoint {
    get throws {
      try MeasurementPoint(device: Device(id: id, category: "meter"), channel: "grid")
    }
  }

  static func file(in root: URL, name: String) throws -> URL {
    guard (1...32).contains(name.count),
      name.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == "-") })
    else { throw SampleError.badAlias }
    return root.appendingPathComponent(
      name == "default" ? "Octopus.plist" : "Octopus-\(name).plist")
  }

  static func all(in root: URL) throws -> [(String, Self)] {
    let files = try FileManager.default.contentsOfDirectory(
      at: root, includingPropertiesForKeys: nil)
    return try files.filter {
      $0.lastPathComponent == "Octopus.plist"
        || ($0.lastPathComponent.hasPrefix("Octopus-") && $0.pathExtension == "plist")
    }.sorted { $0.path < $1.path }.map { file in
      let name = file.deletingPathExtension().lastPathComponent
      return (name == "Octopus" ? "default" : String(name.dropFirst(8)), try load(file))
    }
  }

  /// Pin a single day three UTC dates back to allow for delayed meter data.
  static func setup(at file: URL, direction: FlowDirection) async throws {
    print(
      "Enter the electricity \(direction == .inbound ? "import" : "export") meter details. All inputs are hidden."
    )
    let mpan = try Terminal.prompt("13-digit MPAN: ")
    let serial = try Terminal.prompt("Meter serial: ")
    guard Octopus.validMeter(mpan: mpan, serial: serial) else { throw ProviderError.invalidInput }
    let config: Self
    if FileManager.default.fileExists(atPath: file.path) {
      config = try load(file)
      guard config.mpan == mpan, config.serial == serial, config.direction == direction else {
        throw ProviderError.invalidInput
      }
    } else {
      let existing = try all(in: file.deletingLastPathComponent())
      guard !existing.contains(where: { $0.1.mpan == mpan && $0.1.serial == serial }) else {
        throw SampleError.duplicate
      }
      let midnight = Int64(Date.now.timeIntervalSince1970) / 86400 * 86400
      config = Self(
        id: UUID(), mpan: mpan, serial: serial, dayUTC: midnight - 3 * 86400,
        configuredDirection: direction)
    }
    let secret = try Terminal.prompt("Octopus API key: ")
    guard Octopus.plausibleKey(secret, mpan: mpan, serial: serial) else {
      throw SampleError.badPaste
    }
    let keychain = try Keychain(source: Source(Octopus.discriminator, id: config.id))
    try await keychain.save(secret)
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .xml
    try encoder.encode(config).write(to: file, options: .atomic)
    print("Setup complete. No provider contacted.")
  }

  /// Compare locally. Only replace the stored value after explicit confirmation.
  func checkKey() async throws {
    let keychain = try Keychain(source: Source(Octopus.discriminator, id: id))
    let stored = try await keychain.read()
    if stored == mpan || stored == serial {
      print("The saved key matches a meter identifier.")
    }
    let candidate = try Terminal.prompt("Paste the API key again (hidden): ")
    guard Octopus.plausibleKey(candidate, mpan: mpan, serial: serial) else {
      throw SampleError.badPaste
    }
    guard !candidate.utf8.elementsEqual(stored.utf8) else {
      print("Matches Keychain. This offline comparison cannot verify whether Octopus accepts it.")
      return
    }
    print("Different from Keychain. Type yes to replace the saved key, or press Return to cancel.")
    guard readLine() == "yes" else {
      print("Key unchanged.")
      return
    }
    try await keychain.save(candidate)
    print("Key updated. No provider contacted.")
  }

  /// An explicit direction must never fall back to a different meter.
  static func select(in root: URL, alias: String?, target: SampleTarget?) throws -> Self {
    guard let target else { return try load(file(in: root, name: alias ?? "default")) }
    let direction: FlowDirection
    switch target {
    case .import, .live: direction = .inbound
    case .export: direction = .outbound
    case .load, .charger: throw RoutingError.invalidTarget
    }
    if let alias {
      let meter = try load(file(in: root, name: alias))
      guard meter.direction == direction else { throw SampleError.wrongMeter }
      return meter
    }
    let candidates = try all(in: root).filter { $0.1.direction == direction }
    guard let first = candidates.first else { throw SampleError.setupRequired }
    guard candidates.count == 1 else { throw SampleError.wrongMeter }
    return first.1
  }

  static func load(_ file: URL) throws -> Self {
    guard FileManager.default.fileExists(atPath: file.path) else { throw SampleError.setupRequired }
    let config = try PropertyListDecoder().decode(Self.self, from: Data(contentsOf: file))
    guard config.direction != .net, config.dayUTC >= 0,
      config.dayUTC <= Int64(Date.now.timeIntervalSince1970) - 86400,
      config.dayUTC % 86400 == 0
    else { throw ProviderError.invalidInput }
    return config
  }

  func report(store: Store, week: GridWeek? = nil) async throws -> GridReport {
    let selected = try week ?? GridWeek(endingOn: dayUTC)
    return try await GridReport(
      week: selected, readings: store.measurements(in: selected.window),
      source: source, point: point, direction: direction)
  }

  /// A backfill fills the week independently of the newer sample cursor.
  func collect(
    catalog: PluginCatalog, store: Store, scope: Octopus.Scope, retryAfter401: Bool,
    week: GridWeek? = nil
  )
    async throws
  {
    let source = try source
    let window: Range<Int64>
    if scope == .week {
      guard let gaps = try await report(store: store, week: week).missingWindow else {
        print("All seven days are cached.")
        return
      }
      window = gaps
    } else {
      guard try await store.cursor(for: source) == nil else { return }
      window = dayUTC..<(dayUTC + 86400)
    }
    let dispatcher = try Dispatcher(catalog: catalog, sink: store, concurrency: 1)
    let registered = try await connectMeter(scope: scope, to: dispatcher)
    try await ManualRequest.run(
      for: source, budget: store, cooldown: Self.minimumInterval, retryAfter401: retryAfter401
    ) {
      try await dispatcher.pull(registered, window: window, resume: scope == .sample)
    }
  }

  func sampleSummary(store: Store) async throws {
    let source = try source
    let window = dayUTC..<(dayUTC + 86400)
    let samples = try await store.measurements().filter {
      let sample = $0.observation
      return $0.source == source && sample.point.channel == "grid" && sample.direction == direction
        && sample.quantity.metric == .electricalEnergy && sample.quantity.kind == .intervalTotal
        && sample.quantity.seconds == 1800 && window.contains(sample.startUTC)
    }
    let day = Date(timeIntervalSince1970: Double(dayUTC)).ISO8601Format().prefix(10)
    print("\(day) UTC · \(samples.count)/48 half-hours")
    if !samples.isEmpty {
      let total = samples.reduce(0.0) { $0 + $1.observation.quantity.value } / 1000
      print("Observed grid \(label) " + String(format: "%.3f kWh", total))
    }
    if samples.count < 48 { print("Incomplete day. Missing intervals are unknown.") }
  }
}

enum SampleError: Error {
  case wrongMeter, setupRequired, badPaste, badAlias, duplicate, outsideWeek, mismatch, usage,
    noTariff
}

extension OctopusSample {
  func connectMeter(scope: Octopus.Scope, to dispatcher: Dispatcher) async throws -> Source {
    let keychain = Keychain(source: try source)
    let plugin = try Octopus(
      point: point, direction: direction, scope: scope, mpan: mpan, serial: serial,
      apiKey: { try await keychain.read() })
    return try await dispatcher.register(plugin, id: id)
  }
}

extension SampleError: CommandFailure {
  var message: String {
    switch self {
    case .wrongMeter: "Select one meter matching the requested direction with --meter NAME."
    case .usage: "Run gridless octopus --help."
    case .setupRequired: "Run gridless octopus setup import or gridless octopus setup export first."
    case .duplicate: "Meter already configured. Run gridless octopus meters."
    case .badAlias: "Use a short lowercase meter name with digits or hyphens."
    case .outsideWeek: "Choose a date listed by gridless octopus chart."
    case .noTariff: "One verified agreement must cover the selected week."
    case .mismatch: "Supplier direction differs from setup. Review the selected meter."
    case .badPaste: "Paste only the API key without meter details, spaces or a colon."
    }
  }
}
