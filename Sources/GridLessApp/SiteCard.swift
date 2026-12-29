import Dispatcher
import GridLessCore
import SwiftUI

extension Reading {
  var isSiteChannel: Bool {
    let sample = observation
    guard sample.point.device.category == "distribution", sample.quantity.kind == .instantaneous
    else { return false }
    switch sample.point.channel {
    case "battery": return [.stateOfCharge, .activePower].contains(sample.quantity.metric)
    case "solar", "site-grid", "load", "ev-charging": return sample.quantity.metric == .activePower
    default: return false
    }
  }
}

extension DashboardData {
  /// Keep timestamps per channel since a partial poll can leave an older saved reading.
  var siteRows: [Reading] { additional.filter(\.isSiteChannel) }
}

struct SiteCard: View {
  let data: DashboardData
  @Bindable var model: LedgerModel
  @State private var sampling = false
  @State private var message: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("Site power", systemImage: "bolt.house.fill").font(.headline).foregroundStyle(
          Palette.mint)
        Spacer()
        Button("Read today") { Task { await sample(today: true) } }.disabled(sampling)
        Button("Read charger") { Task { await sample(charger: true) } }.disabled(sampling)
        Button(sampling ? "Reading…" : "Read site") { Task { await sample() } }.disabled(sampling)
      }
      if data.siteRows.isEmpty {
        Text(
          "Connect a site in Terminal with gridless " + HomeFeeds.siteProvider
            + " setup, then choose Read site."
        ).foregroundStyle(Palette.muted).textSelection(.enabled)
      }
      let peak =
        data.siteRows.filter { $0.observation.quantity.metric == .activePower }.map {
          abs($0.observation.quantity.value)
        }.max() ?? 0
      ForEach(data.siteRows, id: \.streamID) { reading in
        SiteReading(reading: reading, peak: max(1, peak))
      }
      if let message { Text(message).foregroundStyle(Palette.amber).font(.caption) }
      Picker(HomeFeeds.siteProvider.capitalized + " collection", selection: $model.siteMinutes) {
        Text("Manual").tag(0)
        ForEach([15, 30, 60], id: \.self) { Text("Every \($0) minutes").tag($0) }
      }
      Toggle("Use one scheduled read every two hours for today’s total", isOn: $model.intraday)
        .disabled(model.siteMinutes == 0)
        .help("Replaces a site snapshot without increasing the request budget.")
      if let status = model.siteStatus {
        Text(status).font(.caption).foregroundStyle(Palette.amber)
      }
      Text(
        "Runs while GridLess is open, including in the menu bar. One daily slot checks history after 04:00 UK time. API charges may apply."
      ).font(.caption)
        .foregroundStyle(Palette.muted)
    }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
  }

  private func sample(charger: Bool = false, today: Bool = false) async {
    guard !sampling else { return }
    sampling = true
    defer { sampling = false }
    message = nil
    do {
      if today {
        try await model.readToday()
      } else {
        try await HomeFeeds.sampleSite(charger: charger)
      }
      await model.reload()
    } catch is MonthlyAllowance.Exhausted {
      message = "Monthly site read limit reached. No request sent."
    } catch let error as ManualRequest.CoolingDown {
      message = "Next read after " + Date(timeIntervalSince1970: Double(error.until)).uk("HH:mm:ss")
    } catch {
      message = "Site unavailable. Check setup and Keychain access."
    }
  }
}

private struct SiteReading: View {
  let reading: Reading
  let peak: Double

  var body: some View {
    let sample = reading.observation
    let value = sample.quantity.value
    let charge = sample.quantity.metric == .stateOfCharge
    HStack {
      Text(title).fontWeight(.medium).frame(minWidth: 80, alignment: .leading)
      GeometryReader { geometry in
        let fraction = charge ? value / 100 : abs(value) / peak
        Capsule().fill(Palette.line).overlay(alignment: .leading) {
          Capsule().fill(
            charge ? Palette.mint : sample.point.channel == "solar" ? Palette.amber : Palette.blue
          )
          .frame(width: geometry.size.width * fraction)
        }
      }.frame(height: 5).accessibilityHidden(true)
      Spacer()
      Text(Date(timeIntervalSince1970: Double(sample.startUTC)).uk("d MMM HH:mm")).font(.caption)
        .foregroundStyle(Palette.muted)
      Text(charge ? String(format: "%.1f%%", value) : String(format: "%.3f kW", abs(value) / 1000))
        .font(.headline.monospacedDigit()).foregroundStyle(charge ? Palette.mint : Palette.blue)
    }
  }

  private var title: String {
    let sample = reading.observation
    let value = sample.quantity.value
    switch sample.point.channel {
    case "ev-charging": return "EV charger"
    case "solar": return value < 0 ? "Solar draw" : "Solar"
    case "site-grid": return value == 0 ? "Grid idle" : value > 0 ? "Grid import" : "Grid export"
    case "battery":
      if sample.quantity.metric == .stateOfCharge { return "Battery" }
      return value == 0 ? "Battery idle" : value > 0 ? "Discharging" : "Charging"
    default: return "Home"
    }
  }
}
