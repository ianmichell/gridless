import SwiftUI

struct Electricity: View {
  let data: DashboardData
  let height: CGFloat
  @Binding var date: Date
  @Binding var period: Period
  @Binding var flow: Flow
  @State private var selected: Date?
  @State private var gapsOnly = false
  @State private var picking = false

  private func inspect(_ stamp: Date) {
    gapsOnly = false
    if period == .day {
      selected = stamp
      return
    }
    guard stamp <= data.latest else { return }
    date = max(data.earliest, stamp)
    period = period == .year ? .month : .day
  }

  private func step(_ offset: Int) -> some View {
    let target = data.adjacent(date, period: period, step: offset)
    return SmallAction(
      symbol: offset < 0 ? "chevron.left" : "chevron.right",
      label: (offset < 0 ? "Previous " : "Next ") + period.rawValue.lowercased()
    ) {
      if let target { date = target }
    }.disabled(target == nil).opacity(target == nil ? 0.32 : 1)
  }

  private var controls: some View {
    HStack(spacing: 10) {
      step(-1)
      Button {
        picking.toggle()
      } label: {
        HStack {
          Text(period.title(data.interval(date, period: period))).font(.title3.weight(.semibold))
          Image(systemName: "chevron.down").font(.caption).foregroundStyle(Palette.muted)
        }
      }.buttonStyle(.plain).popover(isPresented: $picking) {
        DatePicker(
          "Jump to date", selection: $date, in: data.earliest...data.latest,
          displayedComponents: .date
        )
        .datePickerStyle(.graphical).environment(\.timeZone, data.calendar.timeZone)
        .environment(\.calendar, data.calendar).padding().onChange(of: date) { _, _ in
          picking = false
        }
      }
      step(1)
      Button("Latest") { date = data.latest }.buttonStyle(.borderless)
      Spacer()
      Picker("Period", selection: $period) {
        ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
      }.labelsHidden().pickerStyle(.segmented).frame(width: 280)
    }
  }

  var body: some View {
    let bins = data.bins(date, period: period)
    let total = data.total(data.interval(date, period: period))
    let growth = max(height - 820, 0)
    let added = min(growth * 0.4, 350)
    VStack(spacing: 16) {
      controls
      VStack(spacing: 20) {
        HStack(spacing: 18) {
          ForEach(Flow.allCases) { kind in
            Button {
              flow = kind
              selected = nil
            } label: {
              HStack(spacing: 12) {
                Image(systemName: kind.symbol).font(.title3.bold()).foregroundStyle(kind.tint)
                  .frame(width: 34, height: 34).background(kind.tint.opacity(0.12), in: Circle())
                VStack(alignment: .leading, spacing: 3) {
                  Text(kind.rawValue).font(.headline)
                  Text(total[kind].coverage + " half-hours").font(.caption).foregroundStyle(
                    Palette.muted)
                }
                Spacer()
                Text(total[kind].amount).font(
                  .system(size: 23, weight: .semibold, design: .rounded)
                )
                .monospacedDigit().minimumScaleFactor(0.72).lineLimit(1)
                Text("kWh").foregroundStyle(Palette.muted)
              }.padding(13).background(
                kind.tint.opacity(flow == kind ? 0.09 : 0.015),
                in: RoundedRectangle(cornerRadius: 12)
              )
              .overlay(
                RoundedRectangle(cornerRadius: 12).stroke(
                  flow == kind ? kind.tint.opacity(0.7) : Palette.line)
              )
              .contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityAddTraits(flow == kind ? .isSelected : [])
          }
        }
        HStack {
          Text(period.frequency + " " + flow.rawValue.lowercased() + " · kWh").font(.headline)
          Spacer()
          Text("○  Missing    ·    –  Outside history").font(.caption).foregroundStyle(
            Palette.muted)
        }
        EnergyChart(bins: bins, flow: flow, period: period, select: inspect)
          .frame(height: 196 + added).id(bins.first?.id)
      }.padding(20).panel()
      ReadingList(
        bins: bins, period: period, flow: flow, selected: $selected, gapsOnly: $gapsOnly,
        select: inspect
      )
      .frame(height: 264 + growth - added)
    }.onChange(of: period) { _, _ in
      selected = nil
      gapsOnly = false
    }
    .onChange(of: date) { _, _ in selected = nil }
  }
}
