import SwiftUI

struct MenuPanel: View {
  let model: LedgerModel
  @Environment(\.openWindow) private var openWindow
  @Environment(\.dismiss) private var dismiss

  private func open(_ day: Date?) {
    model.focus = day
    model.navigation = UUID()
    dismiss()
    NSApp.activate(ignoringOtherApps: true)
    openWindow(id: "dashboard")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 17) {
      HStack {
        Brand()
        Spacer()
        SmallAction(symbol: "arrow.clockwise", label: "Reload local readings") {
          Task { await model.reload() }
        }
        .disabled(model.busy)
        SettingsLink { Label("Settings", systemImage: "gearshape").labelStyle(.iconOnly) }
          .buttonStyle(.plain).help("Settings…")
        SmallAction(symbol: "power", label: "Quit GridLess") { NSApp.terminate(nil) }
      }
      if let data = model.data {
        if let reading = data.demand {
          TimelineView(.periodic(from: .now, by: 30)) { tick in
            DemandLabel(observation: reading.observation, now: tick.date)
          }
        }
        let total = data.total(data.interval(data.latest, period: .day))
        VStack(alignment: .leading, spacing: 12) {
          Text("LAST METER DAY   ·   " + data.latest.uk("d MMM yyyy").uppercased()).eyebrow()
          HStack(spacing: 16) {
            ForEach(Flow.allCases) { flow in
              VStack(alignment: .leading, spacing: 4) {
                Label(flow.rawValue, systemImage: flow.symbol).font(.callout.weight(.semibold))
                  .foregroundStyle(flow.tint)
                Text(total[flow].amount).font(
                  .system(size: 24, weight: .semibold, design: .rounded))
                Text("kWh · " + total[flow].coverage).font(.caption).foregroundStyle(Palette.muted)
              }.frame(maxWidth: .infinity, alignment: .leading)
            }
          }
          EnergyChart(
            bins: data.bins(data.latest, period: .day), flow: .incoming, period: .day, compact: true
          ) { _ in open(data.latest) }
          .frame(height: 65)
          HStack {
            Text("00:00")
            Spacer()
            Text("Half-hourly import")
            Spacer()
            Text("24:00")
          }.foregroundStyle(Palette.muted).font(.caption2)
        }.padding(15).panel()
        if !data.temperatures.isEmpty {
          VStack(alignment: .leading, spacing: 10) {
            Text("SAVED TEMPERATURES   ·   °C").eyebrow()
            ForEach(data.temperatures.prefix(4)) { row in
              HStack {
                Text(row.name)
                Spacer()
                Text(row.stamp?.uk("d MMM HH:mm") ?? "—").foregroundStyle(Palette.muted).font(
                  .caption)
                Text(row.text).fontWeight(.semibold).monospacedDigit().frame(
                  width: 58, alignment: .trailing)
              }
            }
          }.padding(.horizontal, 3)
        }
        Button {
          open(nil)
        } label: {
          HStack {
            Text("Open dashboard")
            Spacer()
            Image(systemName: "arrow.up.right")
          }
          .font(.headline).foregroundStyle(Palette.base).padding(12)
          .background(Palette.mint, in: RoundedRectangle(cornerRadius: 11))
        }.buttonStyle(.plain)
      } else {
        Loading(model: model)
      }
    }.padding(18).frame(width: 344).background(Palette.base).preferredColorScheme(.dark)
  }
}
