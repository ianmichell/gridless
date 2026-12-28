import GridLessCore
import SwiftUI

/// Card identity is persisted independently of placement or the names of devices.
enum HomeCard: String, Identifiable, CaseIterable {
  case site, climate, usage, grid, weather, devices, prices
  var id: Self { self }
  var title: String {
    switch self {
    case .site: "Site power"
    case .grid: "Grid connection"
    case .climate: "Heating"
    case .usage: "Electricity trend"
    case .weather: "Weather"
    case .devices: "Devices"
    case .prices: "Tariff rates"
    }
  }
}

struct Overview: View {
  let data: DashboardData
  let model: LedgerModel
  let height: CGFloat
  let go: (SectionName) -> Void
  let inspect: (Date, Flow) -> Void
  let customise: () -> Void
  @State private var trend: Flow = .incoming

  var body: some View {
    let active = HomeCard.allCases.filter {
      !model.hidden.contains($0.rawValue) && ($0 != .site || !data.siteRows.isEmpty)
    }
    let extra = min(110, max(0, height - 925) * 0.24)
    VStack(spacing: 16) {
      if active.isEmpty {
        ContentUnavailableView {
          Label("Your overview", systemImage: "rectangle.grid.2x2")
        } description: {
          Text("Choose the information you want to see here.")
        } actions: {
          Button("Choose cards", action: customise)
        }.frame(height: 400)
      }
      ForEach(Array(stride(from: 0, to: active.count, by: 2)), id: \.self) { index in
        let pair = index + 1 < active.count
        let cardHeight: CGFloat = index == 0 ? 355 + extra : 293 + extra
        GeometryReader { geo in
          HStack(spacing: 16) {
            card(active[index]).frame(width: pair ? (geo.size.width - 16) * 0.57 : geo.size.width)
            if pair { card(active[index + 1]) }
          }
        }.frame(height: cardHeight)
      }
    }
  }

  @ViewBuilder private func card(_ item: HomeCard) -> some View {
    Group {
      switch item {
      case .site:
        if let snapshot = SiteSnapshot(data.siteRows) {
          SiteFlow(snapshot: snapshot) { go(.devices) }
        }
      case .grid:
        VStack(alignment: .leading, spacing: 6) {
          CardHeader(title: item.title, icon: "bolt.fill", tint: Palette.mint) { go(.electricity) }
          if let reading = data.demand {
            TimelineView(.periodic(from: .now, by: 30)) { tick in
              DemandLabel(observation: reading.observation, now: tick.date)
            }
          } else {
            Text("Refresh sensors to request grid demand").foregroundStyle(Palette.muted).font(
              .caption)
          }
          BoundaryDiagram(energy: data.total(data.interval(data.latest, period: .day))) {
            inspect(data.latest, $0)
          }
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          HStack {
            Label("Grid", systemImage: "powerplug").fontWeight(.medium)
            Spacer()
            Text("Energy · " + data.latest.uk("d MMM yyyy")).foregroundStyle(Palette.muted)
            Spacer()
            Label("Home", systemImage: "house").fontWeight(.medium)
          }.font(.caption)
        }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
          .background(
            RadialGradient(
              colors: [Palette.mint.opacity(0.105), .clear], center: .trailing, startRadius: 10,
              endRadius: 420))
      case .climate:
        ClimateCard(rows: data.temperatures) { go(.heating) }
      case .usage:
        let summary = MeterTrend(data: data, flow: trend)
        let days = summary.days
        VStack(alignment: .leading, spacing: 13) {
          HStack {
            CardHeader(title: "Last 7 days", icon: "chart.xyaxis.line", tint: trend.tint) {
              go(.electricity)
            }
            Picker("Energy direction", selection: $trend) {
              ForEach(Flow.allCases) { Text($0.rawValue).tag($0) }
            }.labelsHidden().pickerStyle(.segmented).frame(width: 144)
          }
          let total = summary.total
          HStack(alignment: .firstTextBaseline) {
            Text(total.amount).font(.system(size: 24, weight: .semibold, design: .rounded))
            Text("kWh").foregroundStyle(Palette.muted)
            if days.contains(where: { $0[trend].count < $0[trend].expected }) {
              Text("Partial").foregroundStyle(Palette.amber)
            }
            Spacer()
            Text("to " + data.latest.uk("d MMM")).foregroundStyle(Palette.muted).font(.caption)
          }
          EnergyChart(bins: days, flow: trend, period: .week) { inspect($0, trend) }
          HStack {
            if let change = summary.changePercent {
              Text(String(format: "%+.1f%% vs prior week", change)).help(
                "Previous seven days · " + summary.previous.amount + " kWh")
            } else if let prior = summary.previous.kWh,
              summary.previous.count == summary.previous.expected
            {
              Text(String(format: "Prior week %.3f kWh", prior))
            }
            Spacer()
            if let peak = summary.peak {
              Button {
                inspect(peak.start, trend)
              } label: {
                Text(String(format: "Peak %.2f kW · ", peak.kW) + peak.start.uk("d MMM HH:mm"))
              }.buttonStyle(.plain).foregroundStyle(trend.tint).help(
                "Highest observed half-hour average · " + peak.start.uk("HH:mm Z"))
            }
          }.font(.caption).foregroundStyle(Palette.muted)
        }.padding(20)
      case .weather:
        WeatherCard(model: model, customise: customise)
      case .devices:
        VStack(alignment: .leading, spacing: 12) {
          CardHeader(title: "Device readings", icon: "sensor.fill", tint: Palette.blue) {
            go(.devices)
          }
          ForEach(data.deviceRows.prefix(4)) { row in
            DeviceRow(item: row)
          }
          Spacer(minLength: 0)
        }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      case .prices:
        VStack(alignment: .leading, spacing: 11) {
          CardHeader(title: "Unit rates", icon: "tag.fill", tint: Palette.amber) { go(.tariffs) }
          Text("00:00 · p/kWh inc VAT · " + data.latest.uk("d MMM yyyy")).font(.caption)
            .foregroundStyle(Palette.muted)
          if data.prices.isEmpty { Text("No prices saved for this day.") }
          ForEach(data.prices.prefix(5)) { rate in
            HStack {
              Text(rate.name)
              Spacer()
              Text(rate.gross + "p").font(.headline.monospacedDigit()).foregroundStyle(
                rate.flow.tint)
            }
          }
          Spacer(minLength: 0)
        }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
      }
    }.frame(maxWidth: .infinity, maxHeight: .infinity).clipShape(RoundedRectangle(cornerRadius: 18))
      .panel()
  }
}

struct CardHeader: View {
  let title: String
  let icon: String
  let tint: Color
  let action: () -> Void
  var body: some View {
    Button(action: action) {
      HStack(spacing: 8) {
        Image(systemName: icon).foregroundStyle(tint)
        Text(title).font(.system(size: 16, weight: .semibold))
        Spacer()
        Image(systemName: "chevron.right").foregroundStyle(Palette.muted).font(.caption)
      }.contentShape(Rectangle())
    }.buttonStyle(.plain)
  }
}

struct DemandLabel: View {
  let observation: Observation
  let now: Date
  var body: some View {
    let stamp = Date(timeIntervalSince1970: Double(observation.startUTC))
    let fresh = (0...360.0).contains(now.timeIntervalSince(stamp))
    let watts = observation.quantity.value
    HStack {
      Circle().fill(fresh ? Palette.mint : Palette.muted).frame(width: 7, height: 7)
      Text(String(format: "%.3f kW", abs(watts) / 1000)).font(.headline.monospacedDigit())
      Text(watts < 0 ? "export" : watts > 0 ? "import" : "net").foregroundStyle(Palette.muted)
      Spacer()
      Text((fresh ? "" : "Saved · ") + stamp.uk(fresh ? "HH:mm:ss" : "d MMM HH:mm")).font(.caption)
        .foregroundStyle(Palette.muted)
    }.padding(.vertical, 6)
  }
}

extension DashboardData {
  var recentDays: [EnergyBin] {
    (-6...0).compactMap { offset in
      calendar.date(byAdding: .day, value: offset, to: latest).map {
        total(interval($0, period: .day))
      }
    }
  }
}
