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
  /// Reserve the regular slot for snapshots or daily checks. Only longer intervals
  /// have space for one optional historical read between two regular operations.
  public static func run(
    minutes: Int, isolation: isolated (any Actor)? = #isolation,
    pause: @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .seconds($0 * 60)) },
    regular: () async -> Bool, historical: () async -> Void
  ) async {
    guard [15, 30, 60].contains(minutes) else { return }
    do {
      while !Task.isCancelled {
        guard await regular() else { return }
        try await pause(15)
        try Task.checkCancellation()
        if minutes > 15 {
          await historical()
          try await pause(minutes - 15)
        }
      }
    } catch { return }
  }

  /// A manual batch covers at most four local days, newest first.
  public static func batch(endingOn date: Date, calendar: Calendar) -> [Date] {
    (0..<4).compactMap {
      calendar.date(byAdding: .day, value: -$0, to: calendar.startOfDay(for: date))
    }
  }
}
