import Charts
import GridLessCore
import SwiftUI

/// Plot the stored Wh for each five-minute interval. Do not interpolate over gaps.
struct SiteIntervals: View {
  let day: SiteDay
  @State private var selected: String?
  @State private var cursor: Date?

  private struct Channel: Identifiable {
    let name: String
    let point: String
    let flow: FlowDirection
    let color: Color
    var id: String { point + "-" + flow.rawValue }
    func matches(_ sample: Observation) -> Bool {
      sample.quantity.seconds == 300 && sample.point.channel == point && sample.direction == flow
    }
    init(_ name: String, _ point: String, _ flow: FlowDirection, _ color: Color) {
      self.name = name
      self.point = point
      self.flow = flow
      self.color = color
    }
  }

  private let channels: [Channel] = [
    Channel("Grid import", "site-grid", .inbound, Palette.mint),
    Channel("Solar generation", "solar", .outbound, Palette.amber),
    Channel("Battery discharge", "battery", .outbound, Palette.blue),
    Channel("Battery charge", "battery", .inbound, Palette.blue),
    Channel("Home from grid", "load-from-grid", .inbound, Palette.mint),
    Channel("Home from solar", "load-from-solar", .inbound, Palette.amber),
    Channel("Home from battery", "load-from-battery", .inbound, Palette.blue),
    Channel("Battery from solar", "battery-from-solar", .inbound, Palette.amber),
    Channel("Battery from grid", "battery-from-grid", .inbound, Palette.mint),
    Channel("Grid export", "site-grid", .outbound, Palette.amber),
    Channel("Export from solar", "grid-from-solar", .outbound, Palette.amber),
    Channel("Export from battery", "grid-from-battery", .outbound, Palette.blue),
  ]

  var body: some View {
    let available = channels.filter { day.samples.contains(where: $0.matches) }
    if let channel = available.first(where: { $0.id == selected }) ?? available.first {
      let rows = day.samples.filter(channel.matches)
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Picker("Energy", selection: Binding(get: { channel.id }, set: { selected = $0 })) {
            ForEach(available) { Text($0.name).tag($0.id) }
          }.labelsHidden().fixedSize()
          Text("\(rows.count)/\(day.seconds/300) intervals").foregroundStyle(Palette.muted)
          Spacer()
          if let cursor {
            let start = Int64(floor(cursor.timeIntervalSince1970 / 300)) * 300
            let value = rows.first(where: { $0.startUTC == start })?.quantity.value
            Text(
              Date(timeIntervalSince1970: Double(start)).uk("HH:mm Z") + " · "
                + (value.map { String(format: "%.2f Wh", $0) } ?? "Missing")
            ).monospacedDigit()
          } else {
            Text("Wh per five minutes").foregroundStyle(Palette.muted)
          }
        }
        Chart {
          ForEach(rows, id: \.startUTC) { row in
            let stamp = Date(timeIntervalSince1970: Double(row.startUTC))
            BarMark(
              xStart: .value("Start", stamp), xEnd: .value("End", stamp.addingTimeInterval(300)),
              y: .value("Wh", row.quantity.value)
            )
            .foregroundStyle(channel.color.gradient)
          }
          if let cursor { RuleMark(x: .value("Time", cursor)).foregroundStyle(Palette.muted) }
        }
        .chartXScale(domain: day.date...day.date.addingTimeInterval(Double(day.seconds)))
        .chartXAxis {
          AxisMarks(values: .automatic(desiredCount: 7)) { value in
            AxisGridLine()
            AxisValueLabel { if let date = value.as(Date.self) { Text(date.uk("HH:mm")) } }
          }
        }
        .chartXSelection(value: $cursor)
        .frame(height: 155)
      }
    }
  }
}
