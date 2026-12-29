import Foundation

/// Replace one poll per local day with a history check. Sleep never creates a backlog.
public struct CollectionSchedule: Sendable {
  public enum Work: Equatable, Sendable {
    case snapshot
    case history(endingOn: Date)
  }

  private let calendar: Calendar
  private let hour: Int

  /// The caller supplies the site's calendar and the earliest local hour for history.
  public init(calendar: Calendar, historyHour: Int) throws {
    guard (0...23).contains(historyHour) else { throw DispatchFailure.invalidSchedule }
    self.calendar = calendar
    hour = historyHour
  }

  /// An optional intraday history slot replaces a snapshot. Delay the first
  /// request until a half hour is available, even across a midnight restart.
  public func needsIntraday(at now: Date, lastRead: Date?) -> Bool {
    guard now.timeIntervalSince(calendar.startOfDay(for: now)) >= 1800 else { return false }
    return lastRead.map { now.timeIntervalSince($0) >= 7200 } ?? true
  }

  /// Persist the ending date only after a successful check, including an already complete week.
  public func work(at now: Date, lastChecked: Date?) -> Work {
    guard calendar.component(.hour, from: now) >= hour,
      let end = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)),
      lastChecked.map({ $0 < end }) ?? true
    else { return .snapshot }
    return .history(endingOn: end)
  }
}

extension CollectionSchedule {
  /// Short manual batches share the source reservation and server deadline.
  /// A refused reservation has not contacted the provider. Only retry that case.
  public static let historySpacing: Int64 = 30

  /// Process at most four pages. Stop on cancellation, incomplete coverage or any provider error.
  public static func drain(
    _ dates: [Date], isolation: isolated (any Actor)? = #isolation,
    now: () -> Int64 = { Int64(Date().timeIntervalSince1970) },
    pause: (Int64) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
    read: (Date) async throws -> Void
  ) async throws {
    guard dates.count <= 4 else { throw DispatchFailure.invalidSchedule }
    for (index, day) in dates.enumerated() {
      try Task.checkCancellation()
      if index > 0 { try await pause(historySpacing) }
      while true {
        try Task.checkCancellation()
        do {
          try await read(day)
          break
        } catch let blocked as ManualRequest.CoolingDown {
          let delay = blocked.until.subtractingReportingOverflow(now())
          guard !delay.overflow, (1...900).contains(delay.partialValue) else { throw blocked }
          try await pause(delay.partialValue)
        }
      }
    }
  }

  /// A manual batch covers at most four local days, newest first.
  public static func batch(endingOn date: Date, calendar: Calendar) -> [Date] {
    (0..<4).compactMap {
      calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: date))
    }
  }
}

extension CollectionSchedule {
  /// A finite installation history is a sequence of independently checkpointed
  /// manual batches. Never create an open-ended crawl or burst after wake.
  public static func historyQueue(
    _ dates: [Date], isolation: isolated (any Actor)? = #isolation,
    pause: (Int64) async throws -> Void = { try await Task.sleep(for: .seconds($0)) },
    read: (Date) async throws -> Void
  ) async throws {
    guard dates.count <= 366, zip(dates, dates.dropFirst()).allSatisfy({ $0 > $1 }) else {
      throw DispatchFailure.invalidSchedule
    }
    for start in stride(from: 0, to: dates.count, by: 4) {
      try Task.checkCancellation()
      if start > 0 { try await pause(historySpacing) }
      try await drain(
        Array(dates[start...].prefix(4)), isolation: isolation, pause: pause, read: read)
    }
  }
}
