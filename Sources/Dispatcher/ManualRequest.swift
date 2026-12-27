import Foundation
import GridLessCore
import PluginAPI

/// Shared operational state across manual CLI invocations.
public protocol RequestBudget: Sendable {
  func reserveRequest(for source: Source, at now: Int64, cooldown: Int64, retryAfter401: Bool)
    async throws -> Bool
  func markUnauthorized(for source: Source, deadline: Int64) async throws
  func postpone(_ source: Source, until deadline: Int64) async throws
  func nextAttempt(for source: Source) async throws -> Int64?
}

/// Manual reads never automatically retry. The source deadline survives a process restart.
public enum ManualRequest {
  public struct CoolingDown: Error {
    public let until: Int64
  }

  /// Space interactive refreshes from completion. No catch-up bursts after sleep.
  public static func refreshEvery(
    minutes: Int, isolation: isolated (any Actor)? = #isolation, operation: () async -> Bool
  ) async {
    guard minutes > 0 else { return }
    while !Task.isCancelled {
      guard await operation() else { break }
      do { try await Task.sleep(for: .seconds(minutes * 60)) } catch { return }
    }
  }

  /// Run manual reads sharing a source budget in order. Stop on cancellation or failure.
  public static func series<Item: Sendable>(
    _ items: [Item], isolation: isolated (any Actor)? = #isolation,
    pause: @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(6)) },
    read: (Item) async throws -> Void
  ) async throws {
    for (index, item) in items.enumerated() {
      if index > 0 { try await pause() }
      try Task.checkCancellation()
      try await read(item)
    }
  }

  /// Serial weekly pages. The caller returns false on gaps. Errors end the batch immediately.
  public static func weeklyBatch(
    count: Int,
    pause: @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(30)) },
    page: (Int) async throws -> Bool
  ) async throws {
    guard (1...4).contains(count) else { throw ProviderError.invalidInput }
    for index in 0..<count {
      try Task.checkCancellation()
      if index > 0 { try await pause() }
      try Task.checkCancellation()
      if try await !page(index) { return }
    }
  }

  public static func run<T: Sendable>(
    for source: Source, budget: any RequestBudget, cooldown: Int64 = 900,
    retryAfter401: Bool = false, clock: @Sendable () -> Date = { Date() },
    operation: @Sendable () async throws -> T
  ) async throws -> T {
    let now = Int64(clock().timeIntervalSince1970)
    guard cooldown > 0 else { throw ProviderError.invalidInput }
    guard
      try await budget.reserveRequest(
        for: source, at: now, cooldown: cooldown, retryAfter401: retryAfter401)
    else { throw CoolingDown(until: try await budget.nextAttempt(for: source) ?? now + cooldown) }
    do {
      return try await operation()
    } catch let error as ProviderError {
      if case .http(401, nil) = error, !retryAfter401 {
        try await budget.markUnauthorized(for: source, deadline: now + cooldown)
      }
      if case .http(_, let hint?) = error, let deadline = retryDate(hint, relativeTo: clock()) {
        try await budget.postpone(source, until: deadline)
      } else if case .http(429, _) = error {
        // No usable server hint. Back off independently of normal interactive pacing.
        try await budget.postpone(
          source, until: Int64(clock().timeIntervalSince1970.rounded(.up)) + 900)
      }
      throw error
    }
  }

  static func retryDate(_ text: String, relativeTo now: Date) -> Int64? {
    if let seconds = Int64(text), seconds >= 0 {
      let deadline = Int64(now.timeIntervalSince1970.rounded(.up)).addingReportingOverflow(seconds)
      return deadline.overflow ? nil : deadline.partialValue
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
    return formatter.date(from: text).map { Int64($0.timeIntervalSince1970) }
  }
}
