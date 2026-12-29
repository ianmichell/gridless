import GridLessCore
import SwiftUI

/// Never join different sites or carry an older channel into a newer snapshot.
struct SiteSnapshot {
  let date: Date
  let charger: Observation?
  let rows: [Observation]

  init?(_ readings: [Reading]) {
    guard
      let latest = readings.filter({
        $0.isSiteChannel && $0.observation.point.channel != "ev-charging"
      }).max(by: {
        $0.observation.startUTC < $1.observation.startUTC
      })
    else { return nil }
    let sample = latest.observation
    charger = readings.filter {
      $0.source == latest.source && $0.observation.point.device.id == sample.point.device.id
        && $0.isSiteChannel && $0.observation.point.channel == "ev-charging"
    }.map(\.observation).max { $0.startUTC < $1.startUTC }
    date = Date(timeIntervalSince1970: Double(sample.startUTC))
    rows = readings.filter {
      $0.source == latest.source && $0.observation.point.device.id == sample.point.device.id
        && $0.observation.startUTC == sample.startUTC && $0.isSiteChannel
    }.map(\.observation)
  }

  func watts(_ channel: String) -> Double? {
    rows.first { $0.point.channel == channel && $0.quantity.metric == .activePower }?.quantity.value
  }

  var charge: Double? {
    rows.first { $0.quantity.metric == .stateOfCharge }?.quantity.value
  }
}

/// A site snapshot and dated meter totals have different time bases.
struct SiteFlow: View {
  let data: DashboardData
  let local: LocalFeeds
  let details: () -> Void
  let inspect: (Flow) -> Void
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    TimelineView(.periodic(from: .now, by: 5)) { tick in
      scene(now: tick.date)
    }
  }

  private func scene(now: Date) -> some View {
    let live = local.site.flatMap { now.timeIntervalSince($0.date) < 30 ? $0 : nil }
    let site = live ?? SiteSnapshot(data.siteRows)
    let plug = now.timeIntervalSince(local.connectorTime) < 30 ? local.connector : nil
    let estimated = local.settings.singlePhase ? plug?.estimatedWatts : nil
    let cloud = local.settings.charger.isEmpty ? site?.charger : nil
    let watts = estimated ?? cloud?.quantity.value
    let stamp =
      cloud.map { Date(timeIntervalSince1970: Double($0.startUTC)) } ?? local.connectorTime
    let total = data.total(data.interval(data.latest, period: .day))
    return VStack(spacing: 9) {
      CardHeader(title: "Power flow", icon: "bolt.house.fill", tint: Palette.mint, action: details)
      if let site {
        HStack {
          Text((live == nil ? "Cloud · " : "Local · ") + site.date.uk("d MMM · HH:mm:ss") + " UK")
          Spacer()
          Text("\(site.date, style: .relative) ago")
        }.font(.caption).foregroundStyle(Palette.muted)
      } else if let reading = data.demand {
        TimelineView(.periodic(from: .now, by: 30)) { tick in
          DemandLabel(observation: reading.observation, now: tick.date)
        }
      }
      ZStack {
        HouseScene()
        TimelineView(.animation(minimumInterval: 1.0 / 20, paused: reduceMotion || site == nil)) {
          tick in
          PowerPaths(
            site: site, connected: plug?.connected == true, chargerWatts: watts, chargerTime: stamp,
            now: tick.date, reduced: reduceMotion)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
      if let site {
        HStack(spacing: 3) {
          metric(
            (site.watts("site-grid") ?? 0) < 0 ? "Export" : "Grid", site.watts("site-grid"),
            Palette.blue)
          metric(
            site.charge.map { String(format: "Bat. %.0f%%", $0) } ?? "Battery",
            site.watts("battery"), Palette.mint)
          metric(estimated == nil ? "Charger" : "EV est.", watts, .purple)
          metric("Solar", site.watts("solar"), Palette.amber)
          metric("Home", site.watts("load"), .white)
        }
        if let plug {
          Text(plug.connected ? "Car plugged in · local" : "Charger unplugged · local").font(
            .caption)
        } else if let charger = cloud {
          Text(
            "Charger sampled separately · "
              + Date(timeIntervalSince1970: Double(charger.startUTC)).uk("d MMM HH:mm")
          )
          .font(.caption).foregroundStyle(Palette.muted)
        }
      }
      Divider()
      HStack {
        Text(data.latest.uk("d MMM")).foregroundStyle(Palette.muted)
        ForEach(Flow.allCases) { flow in
          Spacer()
          Button {
            inspect(flow)
          } label: {
            Label(flow.rawValue + " " + total[flow].amount + " kWh", systemImage: flow.symbol)
              .foregroundStyle(flow.tint)
          }.buttonStyle(.plain)
        }
      }.font(.callout.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
    }.padding(18).background(
      RadialGradient(
        colors: [Palette.mint.opacity(0.09), .clear],
        center: .trailing, startRadius: 0, endRadius: 350))
  }

  private func metric(_ name: String, _ value: Double?, _ tint: Color) -> some View {
    VStack(spacing: 3) {
      Text(name).font(.caption).foregroundStyle(Palette.muted)
      Text(
        value.map {
          abs($0) < 1000
            ? String(format: "%.0f W", abs($0)) : String(format: "%.2f kW", abs($0) / 1000)
        } ?? "—"
      )
      .font(.headline.monospacedDigit()).foregroundStyle(tint)
    }.lineLimit(1).minimumScaleFactor(0.65).frame(maxWidth: .infinity)
  }
}
