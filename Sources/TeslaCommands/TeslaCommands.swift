import CommandAPI
import Dispatcher
import Foundation
import GridLessCore
import GridLessCredentials
import GridLessStorage
import PluginAPI
import TeslaPlugin

/// Read-only EU energy site. Session credentials stay in Keychain.
public enum TeslaCommands: CommandPlugin {
  public static let provider: any Plugin.Type = Tesla.self
  public static let commands = [
    "today": "", "equipment": "", "setup": "", "check": "", "sample": "",
    "history": "YYYY-MM-DD [--next-missing|--if-missing]",
    "budget": "[monthly-attempts]",
  ]
  public static let sampleTargets: [SampleTarget] = [.load, .live, .charger]

  struct Connection: Codable {
    let id: UUID
    let site: UInt64
    var oauth: Bool?
    var source: Source { get throws { try Source(Tesla.discriminator, id: id) } }
  }

  public static func run(_ args: [String], context: CommandContext) async throws {
    let scan = args.count == 3 && args.last == "--next-missing"
    let missing = args.count == 3 && args.last == "--if-missing"
    let today = args == ["today"]
    let history = today || (args.count == 2 || scan || missing) && args.first == "history"
    let budget = args.first == "budget" && (1...2).contains(args.count)
    guard
      args == ["equipment"] || args == ["check"] || budget || history || args == ["setup"]
        || args == ["sample"]
    else {
      throw RoutingError.unknownCommand
    }
    let file = context.root.appendingPathComponent("Tesla.plist")
    let saved =
      try FileManager.default.fileExists(atPath: file.path)
      ? PropertyListDecoder().decode(Connection.self, from: Data(contentsOf: file)) : nil
    if args == ["setup"] {
      try await connect(file: file, saved: saved)
      return
    }
    guard let saved else { throw SetupRequired() }
    let keychain = try Keychain(source: saved.source)
    if args == ["check"] {
      let raw = try await keychain.read()
      if saved.oauth == true {
        guard let data = Data(base64Encoded: raw) else { throw CredentialError.invalid }
        _ = try JSONDecoder().decode(FleetLogin.Session.self, from: data)
      }
      print("Saved Tesla credentials are readable. No network request made.")
      return
    }
    let point = try MeasurementPoint(
      device: Device(id: saved.id, category: "distribution"), channel: "load")
    let plugin = Tesla(
      point: point, site: saved.site, loadOnly: context.sampleTarget == .load,
      chargerOnly: context.sampleTarget == .charger,
      token: { try await accessToken(keychain, oauth: saved.oauth == true) })
    let store = try Store(at: context.database)
    var setting: Int?
    if budget && args.count == 2 {
      guard let count = Int(args[1]), count >= 0 else { throw ProviderError.invalidInput }
      setting = count
    }
    let limit = try await store.allowance(for: saved.source, defaultLimit: 3000, setting: setting)
    if budget {
      print(
        "Site reads this UTC month · \(limit.used)/\(limit.maximum) attempts · \(limit.remaining) remaining"
      )
      return
    }
    let dispatcher = try Dispatcher(catalog: context.catalog, sink: store, concurrency: 1)
    let source = try await dispatcher.register(plugin, id: saved.id)
    if args == ["equipment"] {
      let labels = try await ManualRequest.run(
        for: source, budget: store, cooldown: CollectionSchedule.historySpacing
      ) {
        try await dispatcher.read(source, using: Tesla.self) { try await $0.equipment() }
      }
      if context.interactiveOutput {
        print(labels.isEmpty ? "No equipment models reported." : labels.joined(separator: "\n"))
      }
      return
    }
    if history {
      let end = try today ? Tesla.today() : Tesla.day(args[1])
      let window: Range<Int64>
      if scan {
        let week = try GridWeek(endingOn: GridWeek.anchor(args[1]))
        guard let gap = try await SiteCoverage.nextGap(in: week, source: source, store: store)
        else {
          if context.interactiveOutput {
            print("All recorded channels cover seven days. No site request made.")
          }
          return
        }
        window = gap
      } else {
        window = end
      }
      if missing, try await SiteCoverage.complete(window, source: source, store: store) {
        if context.interactiveOutput { print("Already complete. No site request made.") }
        return
      }
      try await ManualRequest.run(
        for: source, budget: store, cooldown: CollectionSchedule.historySpacing
      ) {
        do {
          try await dispatcher.pull(source, window: window, resume: false)
        } catch HistoryIssue.rowCount(let count) {
          throw LoginFailure("Unexpected day coverage. Received \(count) history rows.")
        } catch HistoryIssue.wrongBoundary {
          throw LoginFailure("Duplicate, misaligned or out-of-day site timestamp.")
        } catch HistoryIssue.noChannels {
          throw LoginFailure("No supported energy channels in the response.")
        } catch HistoryIssue.schema {
          throw LoginFailure("Unexpected Tesla energy history format.")
        } catch ProviderError.transport {
          throw LoginFailure("Tesla history transport failed.")
        }
      }
      if missing, try await !SiteCoverage.complete(window, source: source, store: store) {
        throw LoginFailure("Incomplete day. Available readings saved.")
      }
      if context.interactiveOutput {
        let noon = Date(timeIntervalSince1970: Double(window.lowerBound + 43200))
        print("Saved site energy · " + String(noon.ISO8601Format().prefix(10)) + " · Europe/London")
        let rows = try await store.measurements(in: window).filter {
          $0.source == source && $0.observation.quantity.metric == .electricalEnergy
            && $0.observation.quantity.seconds == 300
        }
        let groups = Dictionary(grouping: rows, by: \.streamID)
        for key in groups.keys.sorted() {
          guard let series = groups[key], let first = series.first?.observation else { continue }
          let wh = series.reduce(0.0) { $0 + $1.observation.quantity.value }
          print(
            first.point.channel, first.direction?.rawValue ?? "",
            String(format: "%.3f kWh", wh / 1000), "\(series.count)/\(window.count/300)")
        }
      }
      return
    }
    let readings = try await ManualRequest.run(for: source, budget: store) {
      try await dispatcher.pollOnce(source)
    }
    guard context.interactiveOutput else { return }
    for reading in readings {
      print(
        Date(timeIntervalSince1970: Double(reading.startUTC)).ISO8601Format(),
        reading.point.channel, reading.quantity.value, reading.quantity.unit)
    }
  }

  private struct SetupRequired: CommandFailure {
    let message = "Run gridless tesla setup first."
  }
}
