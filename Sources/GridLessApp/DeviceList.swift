import SwiftUI

struct DeviceItem: Identifiable {
  let id: String
  let name: String
  let value: String
  let time: String
  let section: SectionName
}

extension DashboardData {
  var deviceRows: [DeviceItem] {
    var rows = [DeviceItem]()
    if let sample = demand?.observation {
      rows.append(
        DeviceItem(
          id: "grid", name: "Grid demand",
          value: String(format: "%.3f kW", sample.quantity.value / 1000),
          time: Date(timeIntervalSince1970: Double(sample.startUTC)).uk("d MMM HH:mm"),
          section: .electricity))
    }
    for zone in temperatures {
      rows.append(
        DeviceItem(
          id: "zone-\(zone.id)", name: zone.name, value: zone.text,
          time: zone.stamp?.uk("d MMM HH:mm") ?? "No timestamp", section: .heating))
    }
    let day = total(interval(latest, period: .day))
    for flow in Flow.allCases where day[flow].count > 0 {
      rows.append(
        DeviceItem(
          id: flow.rawValue, name: "Meter · " + flow.rawValue, value: day[flow].amount + " kWh",
          time: latest.uk("d MMM yyyy"), section: .electricity))
    }
    for reading in additional where !reading.isSiteChannel {
      let sample = reading.observation
      rows.append(
        DeviceItem(
          id: reading.streamID,
          name: sample.point.device.category + " · " + String(describing: sample.quantity.metric),
          value: sample.quantity.value.formatted() + " " + sample.quantity.unit,
          time: Date(timeIntervalSince1970: Double(sample.startUTC)).uk("d MMM HH:mm"),
          section: .devices))
    }
    return rows
  }
}
struct DeviceRow: View {
  let item: DeviceItem
  var body: some View {
    HStack(spacing: 12) {
      Image(systemName: item.section.icon).foregroundStyle(
        item.section == .heating ? Palette.amber : Palette.mint
      ).frame(width: 32, height: 32).background(.white.opacity(0.06), in: Circle())
      Text(item.name)
      Spacer()
      Text(item.time).font(.caption).foregroundStyle(Palette.muted)
      Text(item.value).font(.headline.monospacedDigit()).frame(minWidth: 74, alignment: .trailing)
    }.contentShape(Rectangle())
  }
}
struct DeviceList: View {
  let data: DashboardData
  let go: (SectionName) -> Void
  var body: some View {
    Text("Latest saved readings by channel").foregroundStyle(Palette.muted)
    ForEach(data.deviceRows) { item in
      if item.section == .devices {
        DeviceRow(item: item).padding().panel()
      } else {
        Button {
          go(item.section)
        } label: {
          DeviceRow(item: item).padding().panel()
        }.buttonStyle(.plain)
      }
    }
  }
}
struct Heating: View {
  let data: DashboardData
  var body: some View {
    HStack(alignment: .top, spacing: 16) {
      ClimateCard(rows: data.temperatures).frame(width: 340, height: 370)
        .panel()
      Temperatures(rows: data.temperatures)
    }
    PowerContextView(rows: data.powerContext)
    HeatingEfficiency(data: data)
  }
}
