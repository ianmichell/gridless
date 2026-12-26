import Foundation
import GridLessCore
import PluginAPI

/// Commit a whole batch with its optional historical cursor in one transaction.
public protocol Ingestion: Sendable {
  func commit(_ readings: [Reading], checkpoint: Checkpoint?) async throws
  func cursor(for source: Source) async throws -> Int64?
}

/// Exclusive upper bound of a successfully fetched historical window.
public struct Checkpoint: Sendable {
  public let source: Source
  public let through: Int64
  public init(source: Source, through: Int64) {
    self.source = source
    self.through = through
  }
}

/// Registration and scheduling failures are independent of provider credentials.
public enum DispatchFailure: Error, Equatable {
  case duplicate, unsupported, busy, invalidSchedule, outsideWindow
}

/// Host-driven scheduler. Each tick is explicit so launchd can wake a sleeping collector.
public actor Dispatcher {
  private let sink: any Ingestion
  private let limit: Int
  private var plugins: [Source: any Plugin] = [:]
  private let catalog: PluginCatalog
  private var active: Set<Source> = []
  private var schedules: [Source: Schedule] = [:]

  private struct Schedule {
    let interval: TimeInterval
    var due: Date
    var failures = 0
  }

  public init(catalog: PluginCatalog, sink: any Ingestion, concurrency: Int = 4) throws {
    guard concurrency > 0 else { throw DispatchFailure.invalidSchedule }
    self.catalog = catalog
    self.sink = sink
    self.limit = concurrency
  }

  /// Allow multiple configured instances, never two types claiming the same namespace.
  @discardableResult
  public func register<P: Plugin>(_ plugin: P, id: UUID, as name: String? = nil) throws -> Source {
    let source = try Source(name ?? P.discriminator, id: id)
    guard catalog.contains(P.self, as: source.discriminator) else {
      throw DispatchFailure.unsupported
    }
    guard plugins[source] == nil else { throw DispatchFailure.duplicate }
    plugins[source] = plugin
    return source
  }

  private func begin(_ source: Source) throws {
    try Task.checkCancellation()
    guard active.count < limit, active.insert(source).inserted else { throw DispatchFailure.busy }
  }

  private func ingest(_ batch: [Observation], from source: Source, through: Int64? = nil)
    async throws
  {
    try Task.checkCancellation()
    try await sink.commit(
      batch.map { Reading(source: source, observation: $0) },
      checkpoint: through.map { Checkpoint(source: source, through: $0) })
  }

  /// Ingest one instantaneous sample without installing a recurring schedule.
  public func pollOnce(_ source: Source) async throws -> [Observation] {
    guard let plugin = plugins[source] as? any PollPlugin else { throw DispatchFailure.unsupported }
    try begin(source)
    defer { active.remove(source) }
    let samples = try await plugin.poll()
    try await ingest(samples, from: source)
    return samples
  }

  /// Fetch a bounded window. Replay explicitly for late corrections.
  public func pull(_ source: Source, window: Range<Int64>, resume: Bool = true) async throws {
    guard let plugin = plugins[source] as? any PullPlugin else { throw DispatchFailure.unsupported }
    try begin(source)
    defer { active.remove(source) }
    let cursor = try await sink.cursor(for: source)
    let start = resume ? max(window.lowerBound, cursor ?? window.lowerBound) : window.lowerBound
    guard start < window.upperBound else { return }
    let batch = try await plugin.pull(start..<window.upperBound)
    guard
      batch.allSatisfy({
        $0.startUTC >= start && $0.startUTC < window.upperBound
          && $0.startUTC + $0.quantity.seconds <= window.upperBound
      })
    else { throw DispatchFailure.outsideWindow }
    try await ingest(batch, from: source, through: resume ? window.upperBound : nil)
  }

  /// Consume until the provider finishes or the owning structured task is cancelled.
  public func watch(_ source: Source) async throws {
    guard let plugin = plugins[source] as? any WatchPlugin else {
      throw DispatchFailure.unsupported
    }
    try begin(source)
    defer { active.remove(source) }
    for try await sample in try await plugin.watch() {
      try await ingest([sample], from: source)
    }
    try Task.checkCancellation()
  }

  /// Configure a recurring poll in seconds. Missed ticks coalesce into one read.
  public func schedule(_ source: Source, every seconds: TimeInterval, starting: Date) throws {
    guard plugins[source] is any PollPlugin else { throw DispatchFailure.unsupported }
    guard seconds.isFinite, seconds > 0 else { throw DispatchFailure.invalidSchedule }
    schedules[source] = Schedule(interval: seconds, due: starting)
  }

  /// Run due jobs in bounded waves. Return failed sources without exposing response payloads.
  public func runDue(at now: Date) async -> Set<Source> {
    var pending = schedules.filter { $0.value.due <= now && !active.contains($0.key) }
      .sorted { $0.value.due < $1.value.due }.map(\.key)
    var failed = Set<Source>()
    await withTaskGroup(of: (Source, Result<Void, Error>).self) { group in
      var running = 0
      while true {
        while active.count < limit, !pending.isEmpty, !Task.isCancelled {
          let source = pending.removeFirst()
          guard let plugin = plugins[source] as? any PollPlugin, !active.contains(source),
            let job = schedules[source], job.due <= now
          else { continue }
          active.insert(source)
          running += 1
          group.addTask {
            do {
              try await self.ingest(plugin.poll(), from: source)
              return (source, .success(()))
            } catch { return (source, .failure(error)) }
          }
        }
        guard running > 0, let (source, result) = await group.next() else { break }
        running -= 1
        active.remove(source)
        guard var job = schedules[source] else { continue }
        switch result {
        case .success:
          job.failures = 0
          job.due = now.addingTimeInterval(job.interval)
        case .failure(let error):
          failed.insert(source)
          if error is CancellationError { continue }
          job.failures = min(job.failures + 1, 10)
          var delay = min(3600, 5 * pow(2, Double(job.failures - 1)))
          if case ProviderError.http(let code, let hint) = error {
            if code == 401 || code == 403 {
              schedules[source] = nil
              continue
            }
            if let hint, let seconds = Double(hint), seconds.isFinite {
              delay = max(delay, seconds)
            }
          }
          job.due = now.addingTimeInterval(delay)
        }
        schedules[source] = job
      }
    }
    return failed
  }
}

extension Dispatcher {
  /// Only the caller-selected account is queried, without starting a scheduled job.
  public func agreements(_ source: Source, account: String) async throws -> TariffHistory {
    guard let plugin = plugins[source] as? any TariffPlugin else {
      throw DispatchFailure.unsupported
    }
    try begin(source)
    defer { active.remove(source) }
    return try await plugin.agreements(account: account)
  }

  /// Request a single published tariff for the reporting window.
  public func rates(_ source: Source, code: String, window: Range<Int64>) async throws
    -> [TariffPeriod]
  {
    guard let plugin = plugins[source] as? any TariffPlugin else {
      throw DispatchFailure.unsupported
    }
    try begin(source)
    defer { active.remove(source) }
    return try await plugin.rates(code: code, window: window)
  }
}

extension Dispatcher {
  /// One logical metadata request, including provider-managed session authentication.
  public func discoverAgreements(_ source: Source) async throws -> TariffHistory {
    guard let plugin = plugins[source] as? any AgreementDiscoveryPlugin else {
      throw DispatchFailure.unsupported
    }
    try begin(source)
    defer { active.remove(source) }
    return try await plugin.discoverAgreements()
  }
}

extension Dispatcher {
  /// A status probe without scheduled polling or persistence.
  public func heatPumpStatus(_ source: Source, account: String) async throws -> [HeatPumpSnapshot] {
    guard let plugin = plugins[source] as? any HeatPumpStatusPlugin else {
      throw DispatchFailure.unsupported
    }
    try begin(source)
    defer { active.remove(source) }
    return try await plugin.heatPumpStatus(account: account)
  }
}

extension Dispatcher {
  /// Run a registered adapter's optional read under the same concurrency rules as ingestion.
  public func read<P: Plugin, T: Sendable>(
    _ source: Source, using type: P.Type,
    operation: @Sendable (P) async throws -> T
  ) async throws -> T {
    guard let plugin = plugins[source] as? P else { throw DispatchFailure.unsupported }
    try begin(source)
    defer { active.remove(source) }
    return try await operation(plugin)
  }
}
