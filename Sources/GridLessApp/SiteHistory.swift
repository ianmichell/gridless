import Dispatcher
import SwiftUI

/// A site comparison is informational. Only the supplier ledger contributes to meter totals.
struct SiteHistory: View {
  let data: DashboardData
  let model: LedgerModel
  @State private var selected: SiteDay.Identity?
  @State private var date: Date
  @State private var importing = false
  @State private var message: String?

  init(data: DashboardData, model: LedgerModel) {
    self.data = data
    self.model = model
    let yesterday = data.calendar.startOfDay(for: Date()).addingTimeInterval(-1)
    _date = State(initialValue: min(data.latest, yesterday))
  }

  private func load() async {
    guard !importing else { return }
    importing = true
    defer { importing = false }
    message = nil
    let target = data.calendar.startOfDay(for: date)
    do {
      try await HomeFeeds.siteHistory(day: target)
      await model.reload()
      selected =
        model.data?.siteDays.first(where: {
          $0.date == target && $0.id.source.discriminator == HomeFeeds.siteProvider
        })?.id
      if selected == nil { message = "Reload local readings to view the saved day." }
    } catch is MonthlyAllowance.Exhausted {
      message = "Monthly site read limit reached. No request sent."
    } catch let error as ManualRequest.CoolingDown {
      message =
        "Next site request after "
        + Date(timeIntervalSince1970: Double(error.until)).uk("d MMM HH:mm:ss") + " UK time."
    } catch {
      message = "Could not import this day. Check site access and availability."
    }
  }

  var body: some View {
    if !data.siteRows.isEmpty || !data.siteDays.isEmpty {
      VStack(alignment: .leading, spacing: 8) {
        HStack {
          Label("Import site history", systemImage: "calendar").font(.headline)
          Spacer()
          DatePicker(
            "UK date", selection: $date,
            in: ...data.calendar.startOfDay(for: Date()).addingTimeInterval(-1),
            displayedComponents: .date
          )
          .environment(\.timeZone, data.calendar.timeZone).disabled(importing)
          Button(importing ? "Importing…" : "Import day") { Task { await load() } }.disabled(
            importing)
        }
        HStack {
          if let next = model.pendingSiteDays.first {
            Text("Next · " + next.uk("d MMM yyyy") + " · \(model.pendingSiteDays.count) remaining")
            if model.historyTask == nil {
              Button("Resume") { model.scheduleHistory() }
            }
            Button("Cancel batch") {
              model.pendingSiteDays = []
              model.scheduleHistory()
            }
          } else {
            Button("Check four days ending here") {
              model.batchStatus = nil
              model.pendingSiteDays = CollectionSchedule.batch(
                endingOn: date, calendar: data.calendar)
              model.scheduleHistory()
            }.disabled(importing)
          }
          Text("30 seconds between days. Complete days skipped.")
            .foregroundStyle(Palette.muted)
        }.font(.callout)
        if let status = model.batchStatus { Text(status).font(.caption) }
        Text(
          message
            ?? "One completed UK day per request. A recent live read can delay the start by up to 15 minutes."
        )
        .font(.caption).foregroundStyle(message == nil ? Palette.muted : Palette.amber)
      }.padding(18).panel()
    }
    if let day = data.siteDays.first(where: { $0.id == selected })
      ?? data.siteDays.first(where: { $0.date < data.calendar.startOfDay(for: Date()) })
    {
      let meter = data.total(data.interval(day.date, period: .day)).incoming
      VStack(alignment: .leading, spacing: 18) {
        HStack {
          Label("Site energy · kWh", systemImage: "sun.max.fill").font(.headline).foregroundStyle(
            Palette.amber)
          Spacer()
          Picker("Recorded day", selection: Binding(get: { day.id }, set: { selected = $0 })) {
            ForEach(data.siteDays) { entry in
              Text(entry.id.source.discriminator.capitalized + " · " + entry.date.uk("d MMM yyyy"))
                .tag(entry.id)
            }
          }.labelsHidden().fixedSize()
        }
        HStack(spacing: 12) {
          metric("Home", day.householdKWh, Palette.mint)
          metric("Solar", day.kWh("solar", .outbound), Palette.amber)
          metric("Grid import", day.kWh("site-grid", .inbound), Palette.mint)
          metric("Battery in", day.chargeKWh, Palette.blue)
          metric("Battery out", day.kWh("battery", .outbound), Palette.blue)
        }
        SiteIntervals(day: day).id(day.id)
        HStack(spacing: 18) {
          breakdown(
            "Home supplied by",
            values: [
              ("Solar", day.kWh("load-from-solar", .inbound), Palette.amber),
              ("Battery", day.kWh("load-from-battery", .inbound), Palette.blue),
              ("Grid", day.kWh("load-from-grid", .inbound), Palette.mint),
            ])
          Divider()
          VStack(alignment: .leading, spacing: 10) {
            Text("Grid import comparison").font(.headline)
            row("Site", day.kWh("site-grid", .inbound))
            row("Meter · " + meter.coverage, meter.kWh)
            row("Site minus meter", day.difference(from: meter))
          }.frame(maxWidth: .infinity)
        }.fixedSize(horizontal: false, vertical: true)
        if day.kWh("site-grid", .outbound) != nil || day.kWh("grid-from-solar", .outbound) != nil
          || day.kWh("grid-from-battery", .outbound) != nil
        {
          Divider()
          HStack(spacing: 24) {
            row("Grid export", day.exportKWh)
            row("From solar", day.kWh("grid-from-solar", .outbound))
            row("From battery", day.kWh("grid-from-battery", .outbound))
          }
        }
        Text(
          "Home is the sum of its three supplies. Battery charge and grid export use complete components when direct totals are absent. A dash means missing or incomplete data."
        ).font(.caption).foregroundStyle(Palette.muted)
      }.padding(20).panel()
      SiteWeek(data: data, day: day)
    }
  }

  private func format(_ value: Double?) -> String {
    value.map { String(format: "%.3f", $0) } ?? "—"
  }

  private func metric(_ label: String, _ value: Double?, _ tint: Color) -> some View {
    VStack(alignment: .leading, spacing: 6) {
      Text(label).foregroundStyle(Palette.muted)
      Text(format(value)).font(.title2.bold().monospacedDigit()).foregroundStyle(tint)
    }.frame(maxWidth: .infinity, alignment: .leading).padding(12).background(
      tint.opacity(0.07), in: RoundedRectangle(cornerRadius: 12))
  }

  private func row(_ label: String, _ value: Double?) -> some View {
    HStack {
      Text(label)
      Spacer()
      Text(format(value)).monospacedDigit()
    }
  }

  private func breakdown(_ label: String, values: [(String, Double?, Color)]) -> some View {
    let maxValue = max(values.compactMap { $0.1 }.max() ?? 0, 0.001)
    return VStack(alignment: .leading, spacing: 10) {
      Text(label).font(.headline)
      ForEach(values.indices, id: \.self) { index in
        let entry = values[index]
        HStack {
          Text(entry.0).frame(width: 58, alignment: .leading)
          GeometryReader { geo in
            Capsule().fill(Palette.line).overlay(alignment: .leading) {
              Capsule().fill(entry.2).frame(width: geo.size.width * ((entry.1 ?? 0) / maxValue))
            }
          }.frame(height: 6)
          Text(format(entry.1)).monospacedDigit().frame(width: 70, alignment: .trailing)
        }
      }
    }.frame(maxWidth: .infinity)
  }
}
