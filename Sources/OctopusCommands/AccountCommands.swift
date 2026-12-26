import CommandAPI
import Dispatcher
import Foundation
import GridLessCore
import GridLessCredentials
import GridLessStorage
import OctopusPlugin

extension OctopusSample {
  private func read<T: Sendable>(
    _ context: CommandContext, store: Store,
    operation: @Sendable @escaping (Octopus) async throws -> T
  ) async throws -> T {
    guard direction == .inbound else { throw SampleError.wrongMeter }
    let dispatcher = try Dispatcher(catalog: context.catalog, sink: store, concurrency: 1)
    let source = try await connectMeter(scope: .sample, to: dispatcher)
    return try await ManualRequest.run(for: source, budget: store, cooldown: Self.minimumInterval) {
      try await dispatcher.read(source, using: Octopus.self, operation: operation)
    }
  }

  /// Pair a verified physical meter without changing the import source or adopting orphan rows.
  func pairExport(context: CommandContext, store: Store) async throws {
    let file = try Self.file(in: context.root, name: "export")
    guard !FileManager.default.fileExists(atPath: file.path) else { throw SampleError.duplicate }
    let match = try await read(context, store: store) { try await $0.pairedExport() }
    guard let match else {
      print("No matching active export point. Use manual export setup.")
      return
    }
    guard try !Self.all(in: context.root).contains(where: { $0.1.mpan == match }) else {
      throw SampleError.duplicate
    }
    let export = Self(
      id: UUID(), mpan: match, serial: serial, dayUTC: dayUTC, configuredDirection: .outbound)
    let key = try await Keychain(source: source).read()
    try await Keychain(source: export.source).save(key)
    let encoder = PropertyListEncoder()
    encoder.outputFormat = .xml
    try encoder.encode(export).write(to: file, options: .withoutOverwriting)
    print("Paired export. Run gridless octopus sample export.")
  }

  func sessions(context: CommandContext, store: Store, slug: String?) async throws {
    if let slug {
      let events = try await read(context, store: store) { try await $0.sessions(slug: slug) }
      try await store.saveSessions(events, for: source, at: Int64(Date.now.timeIntervalSince1970))
      print("Received \(events.count) campaign events.")
    }
    for item in try await store.sessions(for: source) {
      print(
        item.code, item.kind.rawValue, item.start.ISO8601Format(), item.end.ISO8601Format(),
        item.participating.map { $0 ? "participating" : "not participating" } ?? "unknown",
        "tokens", item.tokens.map(String.init) ?? "—", "credit (p)",
        item.creditPence.map { String(describing: $0) } ?? "—")
    }
  }

  /// Resume from the journal. Stop on a partial week or any provider failure.
  func history(weeks: Int, context: CommandContext, store: Store) async throws {
    try await ManualRequest.weeklyBatch(count: weeks) { index in
      let week = try await GridReport.nextIncompleteWeek(
        endingOn: dayUTC, readings: store.measurements(), source: source, point: point,
        direction: direction)
      try await collect(
        catalog: context.catalog, store: store, scope: .week, retryAfter401: false, week: week)
      let report = try await report(store: store, week: week)
      print("Week \(index+1) · \(report.samples.count)/\(week.window.count/1800) intervals")
      if report.missingWindow != nil {
        print("Paused at missing intervals.")
        return false
      }
      return true
    }
  }
}
