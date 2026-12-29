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

  /// Select a display value only. Independent samples cannot balance the site.
  func gridPower(meter: Observation?, now: Date) -> GridPower? {
    let fallback = watts("site-grid").flatMap {
      date <= now ? GridPower(watts: $0, date: date, fromMeter: false) : nil
    }
    guard let meter, meter.quantity.metric == .activePower,
      meter.quantity.kind == .instantaneous, meter.direction == .net,
      meter.origin == .measured
    else { return fallback }
    let stamp = Date(timeIntervalSince1970: Double(meter.startUTC))
    guard stamp <= now, stamp > (fallback?.date ?? .distantPast) else { return fallback }
    return GridPower(watts: meter.quantity.value, date: stamp, fromMeter: true)
  }

  var charge: Double? {
    rows.first { $0.quantity.metric == .stateOfCharge }?.quantity.value
  }
}

struct GridPower {
  let watts: Double
  let date: Date
  let fromMeter: Bool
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
    let grid =
      site?.gridPower(meter: data.demand?.observation, now: now)
      ?? data.demand.flatMap { reading -> GridPower? in
        let sample = reading.observation
        let date = Date(timeIntervalSince1970: Double(sample.startUTC))
        guard date <= now else { return nil }
        return GridPower(watts: sample.quantity.value, date: date, fromMeter: true)
      }
    let plug = now.timeIntervalSince(local.connectorTime) < 30 ? local.connector : nil
    let estimated = local.singlePhase ? plug?.estimatedWatts : nil
    let cloud = !local.hasCharger ? site?.charger : nil
    let watts = estimated ?? cloud?.quantity.value
    let stamp =
      cloud.map { Date(timeIntervalSince1970: Double($0.startUTC)) } ?? local.connectorTime
    let days = data.siteDays.filter { $0.date == data.calendar.startOfDay(for: now) }
    let today =
      days.count == 1
      ? days.first.flatMap { DayCost(day: $0, now: now, tariffs: data.tariffs) } : nil
    let total = data.total(data.interval(data.latest, period: .day))
    return VStack(spacing: 9) {
      CardHeader(title: "Power flow", icon: "bolt.house.fill", tint: Palette.mint, action: details)
      if let site {
        HStack {
          Text((live == nil ? "Cloud · " : "Local · ") + site.date.uk("d MMM · HH:mm:ss") + " UK")
          Spacer()
          if let grid, grid.fromMeter {
            Text("Grid meter · " + grid.date.uk("d MMM HH:mm:ss"))
          } else {
            Text("\(site.date, style: .relative) ago")
          }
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
            site: site, grid: grid, connected: plug?.connected == true, chargerWatts: watts,
            chargerTime: stamp,
            now: tick.date, reduced: reduceMotion)
        }
      }.frame(maxWidth: .infinity, maxHeight: .infinity)
      if let site {
        HStack(spacing: 3) {
          metric(
            (grid?.watts ?? 0) < 0 ? "Export" : "Grid", grid?.watts,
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
      if let grid {
        Text(grid.runningCost(using: data.tariffs))
          .font(.callout.weight(.semibold).monospacedDigit())
          .foregroundStyle(Palette.mint)
          .help(
            "At the sampled grid power and published VAT-inclusive rates. Range covers possible bands. Excludes standing charges and rewards."
          )
      }
      Text(
        today.map { "Today · " + $0.label }
          ?? "Today · use Read today in Devices for interval totals"
      )
      .font(.callout.monospacedDigit()).lineLimit(1).minimumScaleFactor(0.75)
      .help(
        "Estimated site import cost from midnight through consecutive completed intervals. Excludes standing charges, export credits and rewards."
      )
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
