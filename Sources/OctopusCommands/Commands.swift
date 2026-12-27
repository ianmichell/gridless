import CommandAPI
import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage
import OctopusPlugin
import PluginAPI

public enum OctopusCommands: CommandPlugin {
  public static let provider: any Plugin.Type = Octopus.self
  public static let sampleTargets: [SampleTarget] = [.import, .export, .live]
  public static let commands = [
    "recent": "",
    "monthly": "[--meter NAME]", "meters": "", "setup": "[import|export] [--meter NAME]",
    "check": "[--meter NAME]",
    "sample": "[--retry-after-401] [--meter NAME]", "backfill": "[--previous] [--meter NAME]",
    "chart": "[YYYY-MM-DD] [--meter NAME]", "inspect": "[YYYY-MM-DD] [--meter NAME]",
    "summary": "[--meter NAME]", "tariffs": "[discover|account|rates [BAND]] [--meter NAME]",
    "cosy": "status|cached [--meter NAME]", "pair-export": "[--meter NAME]",
    "record-session": "ID KIND START END yes|no|unknown [TOKENS|-] [PENCE|-]",
    "sessions": "[CAMPAIGN] [--meter NAME]",
    "history": "WEEKS [--ending-on YYYY-MM-DD] [--meter NAME]",
  ]
  public static func run(_ args: [String], context: CommandContext) async throws {
    let root = context.root
    let db = context.database
    var words = args
    var alias: String?
    if let index = words.firstIndex(of: "--meter") {
      guard index + 1 < words.count else { throw SampleError.badAlias }
      alias = words[index + 1]
      words.removeSubrange(index...index + 1)
    }

    guard let verb = words.first else { throw SampleError.usage }
    if words == ["recent"], alias == nil {
      try await recent(context)
      return
    }
    if words == ["meters"], alias == nil {
      let configs = try OctopusSample.all(in: root)
      for (name, meter) in configs {
        print("\(name) · \(meter.label) · MPAN ending \(meter.mpan.suffix(3))")
      }
      if FileManager.default.fileExists(atPath: db.path) {
        let store = try Store(at: db)
        let known = try Set(configs.map { try $0.1.source })
        let unassigned = try await store.measurements().filter {
          $0.source.discriminator == Octopus.discriminator && !known.contains($0.source)
        }
        for rows in Dictionary(grouping: unassigned, by: \.source).values {
          print(
            "Unconfigured source · \(rows.count) observations · direction unverified · excluded")
        }
      }
      return
    }
    if words == ["setup"] || words == ["setup", "import"]
      || words == ["setup", "export"]
    {
      try await OctopusSample.setup(
        at: OctopusSample.file(
          in: root, name: alias ?? (words.last == "export" ? "export" : "default")),
        direction: words.last == "export" ? .outbound : .inbound)
      return
    }
    let meter = try OctopusSample.select(in: root, alias: alias, target: context.sampleTarget)
    if words == ["check"] {
      try await meter.checkKey()
      return
    }
    let store = try Store(at: db)
    if context.sampleTarget == .live {
      guard words == ["sample"] else { throw SampleError.usage }
      let dispatcher = try Dispatcher(catalog: context.catalog, sink: store, concurrency: 1)
      let source = try await meter.connectMeter(scope: .sample, to: dispatcher)
      let readings = try await ManualRequest.run(
        for: source, budget: store, cooldown: OctopusSample.minimumInterval
      ) {
        try await dispatcher.pollOnce(source)
      }
      if !context.interactiveOutput && !readings.isEmpty { return }
      if let sample = readings.first {
        print(
          Date(timeIntervalSince1970: Double(sample.startUTC)).ISO8601Format(),
          sample.quantity.value, "W")
      } else {
        throw ProviderError.invalidPage
      }
      return
    }
    if words.count == 3, words.prefix(2) == ["tariffs", "rates"],
      let band = RateBand(rawValue: words[2])
    {
      try await meter.tariffs(
        catalog: context.catalog, store: store, operation: "rates", band: band)
      return
    }
    if words == ["pair-export"] {
      try await meter.pairExport(context: context, store: store)
      return
    }
    if verb == "record-session" {
      guard meter.direction == .inbound else { throw SampleError.wrongMeter }
      let event = try OctopusSample.session(Array(words.dropFirst()))
      try await store.saveSessions(
        [event], for: meter.source, at: Int64(Date.now.timeIntervalSince1970))
      print("Recorded locally. No supplier action taken.")
      return
    }
    if verb == "sessions", words.count <= 2 {
      try await meter.sessions(
        context: context, store: store, slug: words.count == 2 ? words.last : nil)
      return
    }
    if words == ["tariffs", "discover"] || words == ["tariffs"] || words == ["tariffs", "account"]
      || words == ["tariffs", "rates"]
    {
      try await meter.tariffs(
        catalog: context.catalog, store: store, operation: words.count == 2 ? words.last : nil)
      return
    }
    if words == ["cosy", "status"] || words == ["cosy", "cached"] {
      try await meter.heatingStatus(
        catalog: context.catalog, store: store, cached: words.last == "cached",
        display: context.interactiveOutput)
      return
    }
    let history = try await store.history(for: meter.source)
    let prices = try await store.rates(for: meter.source)
    if let history,
      history.direction != meter.direction
    {
      throw SampleError.mismatch
    }
    if verb == "history" {
      guard words.count == 2 || words.count == 4, let weeks = Int(words[1]), (1...4).contains(weeks)
      else { throw SampleError.usage }
      var anchor: Int64?
      if words.count == 4 {
        guard words[2] == "--ending-on", let value = try? GridWeek.anchor(words[3]),
          value >= Int64(weeks * 7 * 86400),
          let week = try? GridWeek(endingOn: value),
          week.window.upperBound <= Int64(Date.now.timeIntervalSince1970)
        else { throw SampleError.usage }
        anchor = value
      }
      try await meter.history(weeks: weeks, endingOn: anchor, context: context, store: store)
      return
    }
    switch words {
    case ["sample"], ["sample", "--retry-after-401"]:
      try await meter.collect(
        catalog: context.catalog, store: store, scope: .sample,
        retryAfter401: words.last == "--retry-after-401")
      try await meter.sampleSummary(store: store)
    case ["backfill", "--previous"]:
      let week = try await GridReport.nextIncompleteWeek(
        endingOn: meter.dayUTC,
        readings: store.measurements(), source: meter.source, point: meter.point,
        direction: meter.direction)
      try await meter.collect(
        catalog: context.catalog, store: store, scope: .week, retryAfter401: false, week: week)
      try Reports.display(
        await meter.report(store: store, week: week), command: "chart", direction: meter.label,
        date: nil)
    case ["monthly"]:
      let months = try await GridMonth.observed(
        readings: store.measurements(), source: meter.source, point: meter.point,
        direction: meter.direction)
      print("Grid \(meter.label) · Europe/London · observed kWh · half-hours")
      for month in months {
        let value = month.kWh.map { String(format: "%.3f", $0) } ?? "—"
        print("\(month.label)  \(value)  \(month.count)/\(month.expected)")
      }
    case ["summary"]: try await meter.sampleSummary(store: store)
    case ["chart"], ["backfill"], ["inspect"]:
      if verb == "backfill" {
        try await meter.collect(
          catalog: context.catalog, store: store, scope: .week, retryAfter401: false)
      }
      let date =
        verb == "inspect"
        ? String(Date(timeIntervalSince1970: Double(meter.dayUTC)).ISO8601Format().prefix(10)) : nil
      try Reports.display(
        await meter.report(store: store), command: verb == "backfill" ? "chart" : verb,
        direction: meter.label, date: date, history: history, prices: prices)
    default:
      guard ["inspect", "chart"].contains(verb), words.count == 2,
        let anchor = try? GridWeek.anchor(words[1])
      else { throw SampleError.usage }
      let week = try GridWeek(endingOn: anchor)
      try Reports.display(
        await meter.report(store: store, week: week), command: verb, direction: meter.label,
        date: verb == "inspect" ? words[1] : nil,
        history: history, prices: prices)
    }
  }
}
