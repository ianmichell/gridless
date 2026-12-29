import Dispatcher
import Foundation
import PluginAPI
import WeatherPlugin

/// A shared read model for the dashboard and its menu bar companion.
@MainActor @Observable
final class LedgerModel {
  let localFeeds = LocalFeeds()
  private(set) var data: DashboardData?
  var message: String?
  var busy = false
  var focus: Date?
  var navigation = UUID()
  var updating = false
  var feedMessage: String?
  private var sensorsStopped = false
  var place = Weather.Place.saved
  var weather: Weather.Report?
  var weatherError: String?
  var fetchingWeather = false
  private var lastForecast: Date?
  var pendingSiteDays = UserDefaults.standard.array(forKey: "pendingSiteDays") as? [Date] ?? [] {
    didSet { UserDefaults.standard.set(pendingSiteDays, forKey: "pendingSiteDays") }
  }
  var historyTask: Task<Void, Never>?
  var batchStatus: String?
  var siteTask: Task<Void, Never>?
  var siteStatus: String?
  var intraday = UserDefaults.standard.bool(forKey: "siteIntraday") {
    didSet { UserDefaults.standard.set(intraday, forKey: "siteIntraday") }
  }

  func readToday() async throws {
    try await HomeFeeds.today()
    UserDefaults.standard.set(Date(), forKey: "siteLastIntraday")
  }

  var siteMinutes = UserDefaults.standard.integer(forKey: "siteMinutes") {
    didSet {
      UserDefaults.standard.set(siteMinutes, forKey: "siteMinutes")
      scheduleSite()
    }
  }

  init() {
    scheduleHistory()
    scheduleSite()
  }

  var selection =
    HomeFeeds.Selection(rawValue: UserDefaults.standard.string(forKey: "sensorSelection") ?? "")
    ?? .both
  {
    didSet { UserDefaults.standard.set(selection.rawValue, forKey: "sensorSelection") }
  }

  var frequency = UserDefaults.standard.integer(forKey: "refreshMinutes") {
    didSet { UserDefaults.standard.set(frequency, forKey: "refreshMinutes") }
  }
  var hidden = Set(UserDefaults.standard.stringArray(forKey: "hiddenCards") ?? []) {
    didSet { UserDefaults.standard.set(Array(hidden), forKey: "hiddenCards") }
  }

  func reload() async {
    guard !busy else { return }
    busy = true
    message = nil
    defer { busy = false }
    do {
      data = try await DashboardData.load(from: HomeFeeds.database)
    } catch is CancellationError { return } catch DashboardData.Failure.missing {
      message = "No local ledger yet. Import a meter with the GridLess CLI."
    } catch DashboardData.Failure.unverified {
      message = "No verified readings. Import readings and discover the meter’s tariff agreement."
    } catch DashboardData.Failure.ambiguous {
      message =
        "More than one meter has the same direction. Select an authoritative source before combining readings."
    } catch { message = "Could not open the ledger. Check the local database and try again." }
    if message != nil { data = nil }
  }

  /// The user-selected cadence only runs while the dashboard is open.
  func schedule() async {
    guard [5, 15, 30].contains(frequency) else { return }
    await ManualRequest.refreshEvery(minutes: frequency) {
      if updating { return true }
      await refreshSensors()
      if sensorsStopped {
        frequency = 0
        return false
      }
      return true
    }
  }

  /// A separate action keeps delayed supplier data off the live sensor cadence.
  func refreshMeters() async {
    guard !updating else { return }
    updating = true
    defer { updating = false }
    feedMessage = nil
    do {
      try await HomeFeeds.recentMeters()
    } catch is CancellationError { return } catch let error as ManualRequest.CoolingDown {
      feedMessage =
        "Next meter request after "
        + Date(timeIntervalSince1970: Double(error.until)).uk("HH:mm:ss") + " UK time."
    } catch {
      feedMessage = "Meter update incomplete. Check the connection and Keychain access."
    }
    await reload()
  }

  /// Preserve cached measurements on failure, including any successful first read.
  func refreshSensors() async {
    guard !updating else { return }
    updating = true
    feedMessage = nil
    defer { updating = false }
    sensorsStopped = false
    var feed = HomeFeeds.Feed.power
    do {
      try await ManualRequest.series(selection.feeds) { next in
        feed = next
        try await HomeFeeds.refresh(next)
        await reload()
      }
      if !hidden.contains("weather") { await updateWeather() }
    } catch is CancellationError { return } catch let cooldown as ManualRequest.CoolingDown {
      feedMessage =
        "Please wait until " + Date(timeIntervalSince1970: Double(cooldown.until)).uk("HH:mm:ss")
        + " UK time before refreshing."
    } catch {
      // A transient heating failure must not turn off independent grid demand.
      // Stop for authentication or throttling failures shared by both feeds.
      sensorsStopped = feed == .power || Self.sharedFeedFailure(error)
      feedMessage =
        feed.rawValue
        + " unavailable. Check the feed and Keychain access. Saved readings are retained."
    }
  }

  static func sharedFeedFailure(_ error: Error) -> Bool {
    if case ProviderError.http(let status, _) = error {
      return [401, 403, 429].contains(status)
    }
    return false
  }

  func choose(_ town: Weather.Place) async {
    do {
      try PropertyListEncoder().encode(town).write(to: Weather.Place.file, options: .atomic)
      place = town
      weather = nil
      lastForecast = nil
      await updateWeather()
    } catch { weatherError = "Could not save this location." }
  }

  func updateWeather() async {
    guard !fetchingWeather, let place,
      Date.now.timeIntervalSince(lastForecast ?? .distantPast) >= 900
    else { return }
    fetchingWeather = true
    defer { fetchingWeather = false }
    do {
      let report = try await HomeFeeds.weather { try await $0.current(at: place) }
      guard self.place == place else { return }
      weather = report
      lastForecast = Date()
      weatherError = nil
      do {
        try await HomeFeeds.recordWeather(report, source: HomeFeeds.weatherSource(for: place))
        await reload()
      } catch { weatherError = "Could not save the outdoor estimate." }
    } catch is CancellationError { return } catch {
      weatherError = "Forecast unavailable. Try again later."
    }
  }
}
