import Darwin
import Dispatcher
import Foundation
import GridLessCore
import GridLessCredentials
import GridLessStorage
import OctopusPlugin
import PluginAPI

/// One manually configured meter. Only the API key lives in Keychain.
struct OctopusSample: Codable {
  let id: UUID
  let mpan: String
  let serial: String
  let dayUTC: Int64

  private static func prompt(_ label: String) throws -> String {
    var buffer = [CChar](repeating: 0, count: 512)
    defer { buffer.withUnsafeMutableBytes { _ = memset_s($0.baseAddress, $0.count, 0, $0.count) } }
    guard readpassphrase(label, &buffer, 512, RPP_REQUIRE_TTY) != nil,
      let value = buffer.withUnsafeBufferPointer({ ptr in
        ptr.baseAddress.flatMap { String(validatingCString: $0) }
      }),
      !value.isEmpty, value.utf8.count < 511
    else { throw ProviderError.invalidInput }
    return value
  }

  /// Pin a single day three UTC dates back to allow for delayed meter data.
  static func setup(at file: URL) async throws {
    print("Enter the electricity import meter details. All inputs are hidden.")
    let mpan = try prompt("13-digit MPAN: ")
    let serial = try prompt("Meter serial: ")
    guard Octopus.validMeter(mpan: mpan, serial: serial) else { throw ProviderError.invalidInput }
    let config: Self
    if FileManager.default.fileExists(atPath: file.path) {
      config = try load(file)
      guard config.mpan == mpan, config.serial == serial else { throw ProviderError.invalidInput }
    } else {
      let midnight = Int64(Date.now.timeIntervalSince1970) / 86400 * 86400
      config = Self(id: UUID(), mpan: mpan, serial: serial, dayUTC: midnight - 3 * 86400)
    }
    let secret = try prompt("Octopus API key: ")
    let keychain = try Keychain(source: Source(Octopus.discriminator, id: config.id))
    try await keychain.save(secret)
    try PropertyListEncoder().encode(config).write(to: file, options: .atomic)
    print("Setup complete. No provider contacted.")
  }

  static func load(_ file: URL) throws -> Self {
    guard FileManager.default.fileExists(atPath: file.path) else { throw SampleError.setupRequired }
    let config = try PropertyListDecoder().decode(Self.self, from: Data(contentsOf: file))
    guard config.dayUTC >= 0, config.dayUTC <= Int64(Date.now.timeIntervalSince1970) - 86400,
      config.dayUTC % 86400 == 0
    else { throw ProviderError.invalidInput }
    return config
  }

  /// Repeating an already successful sample is offline, even if coverage was partial.
  func report(store: Store, live: Bool) async throws {
    let source = try Source(Octopus.discriminator, id: id)
    let window = dayUTC..<(dayUTC + 86400)
    if live, try await store.cursor(for: source) == nil {
      guard
        try await store.reserveRequest(
          for: source, at: Int64(Date.now.timeIntervalSince1970), cooldown: 900)
      else { throw SampleError.cooldown }
      let dispatcher = try Dispatcher(catalog: Integrations.catalog(), sink: store, concurrency: 1)
      let registered = try await Integrations.connectMeter(
        id: id, mpan: mpan, serial: serial, to: dispatcher)
      try await dispatcher.pull(registered, window: window)
    }
    let samples = try await store.measurements().filter {
      let sample = $0.observation
      return $0.source == source && sample.point.channel == "grid" && sample.direction == .inbound
        && sample.quantity.metric == .electricalEnergy && sample.quantity.kind == .intervalTotal
        && sample.quantity.seconds == 1800 && window.contains(sample.startUTC)
    }
    let day = Date(timeIntervalSince1970: Double(dayUTC)).ISO8601Format().prefix(10)
    print("\(day) UTC · \(samples.count)/48 half-hours")
    if !samples.isEmpty {
      let total = samples.reduce(0.0) { $0 + $1.observation.quantity.value } / 1000
      print("Observed grid import " + String(format: "%.3f kWh", total))
    }
    if samples.count < 48 { print("Incomplete day. Missing intervals are unknown.") }
  }
}

enum SampleError: Error { case setupRequired, cooldown }
