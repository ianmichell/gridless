import SwiftUI

struct ReadingList: View {
  let bins: [EnergyBin]
  let period: Period
  let flow: Flow
  @Binding var selected: Date?
  @Binding var gapsOnly: Bool
  let select: (Date) -> Void

  var body: some View {
    let visible = bins.filter { !gapsOnly || $0[flow].incomplete }
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Text(period == .day ? "Intervals" : period.frequency + " totals").font(.headline)
        Spacer()
        Toggle("Gaps only", isOn: $gapsOnly).toggleStyle(.checkbox).font(.caption)
      }
      HStack {
        Text(period == .day ? "Time · UTC offset" : period.unit.capitalized)
        Spacer()
        Text("Import kWh").foregroundStyle(Palette.mint).frame(width: 78, alignment: .trailing)
        Text("Export kWh").foregroundStyle(Palette.amber).frame(width: 78, alignment: .trailing)
        Text(flow == .incoming ? "In slots" : "Out slots").frame(width: 95, alignment: .trailing)
      }.font(.caption).foregroundStyle(Palette.muted)
      ScrollViewReader { proxy in
        ScrollView {
          LazyVStack(spacing: 2) {
            if visible.isEmpty {
              Text("No gaps in this period").foregroundStyle(Palette.muted).padding(.top, 30)
            }
            ForEach(visible) { bin in
              Button {
                select(bin.id)
              } label: {
                HStack {
                  Text(bin.id.uk(period.rowFormat)).frame(width: 120, alignment: .leading)
                  GeometryReader { geo in
                    if let amount = bin[flow].kWh,
                      let top = bins.compactMap({ $0[flow].kWh }).max(), top > 0
                    {
                      Capsule().fill(flow.tint.opacity(0.58)).frame(
                        width: max(2, geo.size.width * amount / top), height: 5
                      ).frame(maxHeight: .infinity)
                    }
                  }.frame(height: 14)
                  Spacer()
                  Text(bin.incoming.amount).frame(width: 78, alignment: .trailing)
                  Text(bin.outgoing.amount).frame(width: 78, alignment: .trailing)
                  Text(bin[flow].coverage).frame(width: 66, alignment: .trailing)
                    .foregroundStyle(
                      bin[flow].incomplete ? Palette.amber : Palette.muted)
                }.font(.callout.monospacedDigit()).padding(.vertical, 5)
                  .background(bin.id == selected ? flow.tint.opacity(0.18) : .clear)
                  .contentShape(Rectangle())
              }.buttonStyle(.plain).id(bin.id)
            }
          }
        }.onChange(of: selected) { _, stamp in
          if let stamp { proxy.scrollTo(stamp, anchor: .center) }
        }.id(bins.first?.id)
      }
    }.padding(.trailing, 8).frame(maxHeight: .infinity, alignment: .top).padding(18).panel()
  }
}

struct Temperatures: View {
  let rows: [TemperatureRow]
  var body: some View {
    VStack(alignment: .leading, spacing: 13) {
      Label("Latest heating", systemImage: "thermometer.medium").font(.headline)
      Text("Saved readings · °C").font(.caption).foregroundStyle(Palette.muted)
      if rows.isEmpty {
        Text("No saved temperatures").foregroundStyle(Palette.muted)
      }
      ForEach(rows) { row in
        HStack {
          VStack(alignment: .leading, spacing: 2) {
            Text(row.name).fontWeight(.medium)
            Text(row.stamp?.uk("d MMM yyyy · HH:mm") ?? "Time unknown").font(.caption2)
              .foregroundStyle(Palette.muted)
          }
          Spacer()
          Text(row.text).font(.system(size: 18, weight: .medium, design: .rounded))
            .monospacedDigit()
        }.help(row.target.map { String(format: "Target %.1f °C", $0) } ?? "Target unavailable")
      }
    }.frame(maxWidth: .infinity, minHeight: 188, alignment: .topLeading).padding(18).panel()
  }
}
