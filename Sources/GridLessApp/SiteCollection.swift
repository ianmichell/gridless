import Dispatcher
import Foundation

extension LedgerModel {
  /// Own one task for the app lifetime, including when only the menu bar remains visible.
  func scheduleSite() {
    siteTask?.cancel()
    siteTask = nil
    siteStatus = nil
    let minutes = siteMinutes
    guard [15, 30, 60].contains(minutes),
      let zone = TimeZone(identifier: "Europe/London")
    else { return }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    guard let schedule = try? CollectionSchedule(calendar: calendar, historyHour: 4) else { return }
    siteTask = Task { [weak self] in
      await CollectionSchedule.run(minutes: minutes) { [weak self] in
        guard let self, !Task.isCancelled else { return false }
        return await self.collectSite(schedule)
      } historical: { [weak self] in
        await self?.backfillSite()
      }
    }
  }

  private func backfillSite() async {
    guard let day = pendingSiteDays.first else { return }
    do {
      try await HomeFeeds.backfillSite(day: day)
      try Task.checkCancellation()
      guard pendingSiteDays.first == day else { return }
      pendingSiteDays.removeFirst()
      batchStatus = pendingSiteDays.isEmpty ? "Four-day check complete." : nil
      await reload()
    } catch is CancellationError { return } catch is ManualRequest.CoolingDown {
      batchStatus = "Deferred until the next history slot."
    } catch {
      guard !Task.isCancelled, pendingSiteDays.first == day else { return }
      pendingSiteDays = []
      batchStatus = "Stopped at " + day.uk("d MMM") + ". Check site coverage and access."
      await reload()
    }
  }

  private func collectSite(_ schedule: CollectionSchedule) async -> Bool {
    let defaults = UserDefaults.standard
    let key = "siteHistoryCheckedThrough"
    let work = schedule.work(at: Date(), lastChecked: defaults.object(forKey: key) as? Date)
    do {
      switch work {
      case .snapshot:
        try await HomeFeeds.sampleSite()
      case .history(let end):
        try await HomeFeeds.siteHistory(day: end, nextMissing: true)
        defaults.set(end, forKey: key)
      }
      try Task.checkCancellation()
      siteStatus = nil
      await reload()
      return true
    } catch is CancellationError {
      return false
    } catch let deadline as ManualRequest.CoolingDown {
      guard !Task.isCancelled else { return false }
      siteStatus =
        "Site read deferred. Available after "
        + Date(timeIntervalSince1970: Double(deadline.until)).uk("d MMM HH:mm:ss") + " UK time."
      return true
    } catch {
      guard !Task.isCancelled else { return false }
      siteMinutes = 0
      siteStatus =
        error is MonthlyAllowance.Exhausted
        ? "Site schedule stopped. Monthly read limit reached."
        : "Site schedule stopped. Check the connection and Keychain access."
      return false
    }
  }
}
