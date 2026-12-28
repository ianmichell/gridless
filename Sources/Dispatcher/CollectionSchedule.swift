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
