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
    var first = true
    siteTask = Task { [weak self] in
      await ManualRequest.refreshEvery(minutes: minutes) { [weak self] in
        guard let self, !Task.isCancelled else { return false }
        if first {
          first = false
          if !self.pendingSiteDays.isEmpty { return true }
        }
        return await self.collectSite(schedule)
      }
    }
  }

  /// Restart only on explicit queue changes or launch. The persisted queue shrinks after each success.
  func scheduleHistory() {
    historyTask?.cancel()
    historyTask = nil
    batchStatus = nil
    guard !pendingSiteDays.isEmpty else { return }
    let dates = pendingSiteDays
    historyTask = Task { [weak self] in
      guard let self else { return }
      do {
        try await CollectionSchedule.historyQueue(dates) { day in
          do {
            try await HomeFeeds.backfillSite(day: day)
          } catch let wait as ManualRequest.CoolingDown {
            if !Task.isCancelled {
              self.batchStatus =
                "Waiting until " + Date(timeIntervalSince1970: Double(wait.until)).uk("HH:mm:ss")
                + " UK time."
            }
            throw wait
          }
          try Task.checkCancellation()
          guard self.pendingSiteDays.first == day else { throw CancellationError() }
          self.pendingSiteDays.removeFirst()
          self.batchStatus = self.pendingSiteDays.isEmpty ? "History check complete." : nil
          if self.pendingSiteDays.isEmpty || self.pendingSiteDays.count.isMultiple(of: 16) {
            await self.reload()
          }
        }
      } catch {
        guard !Task.isCancelled, let day = self.pendingSiteDays.first else { return }
        self.historyTask = nil
        self.batchStatus =
          "Stopped at " + day.uk("d MMM") + ". Check coverage, budget and site access."
        await self.reload()
      }
    }
  }

  private func collectSite(_ schedule: CollectionSchedule) async -> Bool {
    let defaults = UserDefaults.standard
    let key = "siteHistoryCheckedThrough"
    let work = schedule.work(at: Date(), lastChecked: defaults.object(forKey: key) as? Date)
    do {
      switch work {
      case .snapshot:
        let last = defaults.object(forKey: "siteLastIntraday") as? Date
        if intraday && schedule.needsIntraday(at: Date(), lastRead: last) {
          try await readToday()
        } else {
          try await CollectionSchedule.drain([Date()]) { _ in
            try await HomeFeeds.sampleSite()
          }
        }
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
