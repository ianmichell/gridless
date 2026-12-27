import CommandAPI
import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage
import PluginAPI

extension OctopusCommands {
  /// Use the last fully elapsed UK day, independently of the initial test sample.
  static func recentWeek(now: Date) throws -> GridWeek {
    guard let zone = TimeZone(identifier: "Europe/London") else { throw ProviderError.invalidInput }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let midnight = calendar.startOfDay(for: now)
    return try GridWeek(endingOn: Int64(midnight.timeIntervalSince1970) - 1)
  }

  /// One gap-bounded request per direction. Never choose among competing meters silently.
  static func recent(_ context: CommandContext) async throws {
    let meters = try OctopusSample.all(in: context.root).map(\.1)
    guard !meters.isEmpty else { throw SampleError.setupRequired }
    guard Set(meters.map(\.direction)).count == meters.count else { throw SampleError.wrongMeter }
    let week = try recentWeek(now: Date())
    let store = try Store(at: context.database)
    var missing = [OctopusSample]()
    for meter in meters {
      if try await meter.report(store: store, week: week).missingWindow != nil {
        missing.append(meter)
      }
    }
    try await ManualRequest.series(missing) { meter in
      try await meter.collect(
        catalog: context.catalog, store: store, scope: .week, retryAfter401: false, week: week)
    }
    if context.interactiveOutput {
      for meter in meters {
        let report = try await meter.report(store: store, week: week)
        print(meter.label, "·", report.samples.count, "of", week.window.count / 1800, "half-hours")
      }
    }
  }
}
