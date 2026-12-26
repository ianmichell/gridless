import Foundation
import GridLessCore
import GridLessStorage

enum Commands {
  static let usage = """
    gridless meters | plugins | init | backup
    gridless setup octopus [import|export] [--meter NAME]
    gridless check octopus [--meter NAME]
    gridless sample octopus [--retry-after-401] [--meter NAME]
    gridless backfill [--meter NAME]
    gridless summary | inspect [YYYY-MM-DD] | chart [--meter NAME]
    gridless tariffs [account|rates] [--meter NAME]
    """

  static func run(_ args: [String], root: URL, db: URL) async throws {
    var words = args
    var alias = "default"
    if let index = words.firstIndex(of: "--meter") {
      guard index + 1 < words.count else { throw SampleError.badAlias }
      alias = words[index + 1]
      words.removeSubrange(index...index + 1)
    }
    let file = try OctopusSample.file(in: root, name: alias)
    guard let verb = words.first else { throw SampleError.usage }
    if words == ["meters"] {
      let configs = try OctopusSample.all(in: root)
      for (name, meter) in configs {
        print("\(name) · \(meter.label) · MPAN ending \(meter.mpan.suffix(3))")
      }
      if FileManager.default.fileExists(atPath: db.path) {
        let store = try Store(at: db)
        let known = try Set(configs.map { try $0.1.source })
        let unassigned = try await store.measurements().filter {
          $0.source.discriminator == "octopus" && !known.contains($0.source)
        }
        for rows in Dictionary(grouping: unassigned, by: \.source).values {
          print(
            "Unconfigured source · \(rows.count) observations · direction unverified · excluded")
        }
      }
      return
    }
    if words == ["setup", "octopus"] || words == ["setup", "octopus", "import"]
      || words == ["setup", "octopus", "export"]
    {
      try await OctopusSample.setup(
        at: file, direction: words.last == "export" ? .outbound : .inbound)
      return
    }
    guard ["sample", "check", "summary", "inspect", "chart", "tariffs", "backfill"].contains(verb)
    else { throw SampleError.usage }
    let meter = try OctopusSample.load(file)
    if words == ["check", "octopus"] {
      try await meter.checkKey()
      return
    }
    let store = try Store(at: db)
    if words == ["tariffs"] || words == ["tariffs", "account"] || words == ["tariffs", "rates"] {
      try await meter.tariffs(store: store, operation: words.count == 2 ? words.last : nil)
      return
    }
    let history = try await store.history(for: meter.source)
    let prices = try await store.rates(for: meter.source)
    if let history,
      history.direction != meter.direction
    {
      throw SampleError.mismatch
    }
    switch words {
    case ["sample", "octopus"], ["sample", "octopus", "--retry-after-401"]:
      try await meter.collect(
        store: store, scope: .sample, retryAfter401: words.last == "--retry-after-401")
      try await meter.sampleSummary(store: store)
    case ["summary"]: try await meter.sampleSummary(store: store)
    case ["chart"], ["backfill"], ["inspect"]:
      if verb == "backfill" {
        try await meter.collect(store: store, scope: .week, retryAfter401: false)
      }
      let date =
        verb == "inspect"
        ? String(Date(timeIntervalSince1970: Double(meter.dayUTC)).ISO8601Format().prefix(10)) : nil
      try Reports.display(
        await meter.report(store: store), command: verb == "backfill" ? "chart" : verb,
        direction: meter.label, date: date, history: history, prices: prices)
    default:
      guard verb == "inspect", words.count == 2 else { throw SampleError.usage }
      try Reports.display(
        await meter.report(store: store), command: verb, direction: meter.label, date: words[1],
        history: history, prices: prices)
    }
  }
}
