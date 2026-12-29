import SwiftUI

enum SectionName: String, CaseIterable, Identifiable {
  case overview = "Overview"
  case insights = "Insights"
  case devices = "Devices"
  case electricity = "Electricity"
  case heating = "Heating"
  case tariffs = "Tariffs"
  var id: Self { self }
  var icon: String {
    switch self {
    case .overview: "house.fill"
    case .insights: "chart.line.uptrend.xyaxis"
    case .devices: "square.grid.2x2.fill"
    case .electricity: "chart.bar.fill"
    case .heating: "thermometer.medium"
    case .tariffs: "tag.fill"
    }
  }
}

struct Dashboard: View {
  let data: DashboardData
  let model: LedgerModel
  @AppStorage("compactSidebar") private var compact = false
  @State private var customising = false
  @State private var page: SectionName
  @State private var date: Date
  @State private var period: Period
  @State private var flow: Flow = .incoming

  init(data: DashboardData, model: LedgerModel, focus: Date?) {
    self.data = data
    self.model = model
    _date = State(initialValue: focus ?? data.latest)
    _period = State(initialValue: focus != nil ? .day : .month)
    _page = State(initialValue: focus != nil ? .electricity : .overview)
  }

  private var sidebar: some View {
    VStack(alignment: .leading, spacing: 6) {
      HStack(spacing: 0) {
        if !compact {
          Brand()
          Spacer(minLength: 0)
        }
        SmallAction(
          symbol: compact ? "chevron.right" : "chevron.left",
          label: compact ? "Expand sidebar" : "Collapse sidebar"
        ) { compact.toggle() }
      }.frame(maxWidth: .infinity).padding(.vertical, 12)
      ForEach(SectionName.allCases) { item in
        if item == .electricity { Divider().padding(.vertical, 10) }
        Button {
          page = item
        } label: {
          HStack(spacing: 11) {
            Image(systemName: item.icon).frame(width: 20)
            if !compact {
              Text(item.rawValue)
              Spacer()
            }
          }.font(.system(size: 14, weight: page == item ? .semibold : .regular))
            .padding(.horizontal, 12).frame(height: 40)
            .foregroundStyle(page == item ? Palette.mint : .white.opacity(0.78))
            .background(
              page == item ? Palette.mint.opacity(0.115) : .clear,
              in: RoundedRectangle(cornerRadius: 10)
            )
            .contentShape(Rectangle())
        }.buttonStyle(.plain).help(item.rawValue).accessibilityLabel(item.rawValue)
          .accessibilityAddTraits(page == item ? .isSelected : [])
      }
      Spacer()
      Divider()
      SettingsLink {
        if compact {
          Image(systemName: "gearshape").accessibilityLabel("Settings")
        } else {
          Label("Settings…", systemImage: "gearshape")
        }
      }
      .buttonStyle(.plain).padding(.vertical, 8)
      .frame(maxWidth: .infinity, alignment: compact ? .center : .leading).help("Settings")
      if !compact {
        Label("Local ledger", systemImage: "internaldrive").font(.callout).padding(.top, 10)
        Text("Europe/London").font(.caption).foregroundStyle(Palette.muted)
      }
    }.labelStyle(.titleAndIcon).padding(compact ? 10 : 17).frame(width: compact ? 64 : 204)
      .background(Color.black.opacity(0.23))
  }

  var body: some View {
    HStack(spacing: 0) {
      sidebar
      Divider()
      GeometryReader { geo in
        ScrollView {
          VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
              Text(page.rawValue).font(.system(size: 29, weight: .bold, design: .rounded))
              Spacer()
              Label("Meter data through " + data.latest.uk("d MMM yyyy"), systemImage: "calendar")
                .font(.callout).foregroundStyle(Palette.muted)
              if page == .overview {
                Button("Customise", systemImage: "slider.horizontal.3") { customising = true }
              }
              Button(
                model.updating ? "Refreshing…" : "Refresh sensors",
                systemImage: "antenna.radiowaves.left.and.right"
              ) {
                Task { await model.refreshSensors() }
              }.disabled(model.updating).buttonStyle(.borderedProminent).foregroundStyle(
                Palette.base)
              SmallAction(
                symbol: "arrow.clockwise", label: "Reload local readings",
                action: { Task { await model.reload() } }
              )
              .keyboardShortcut("r")
            }
            if let message = model.feedMessage { Text(message).foregroundStyle(Palette.amber) }
            switch page {
            case .overview:
              Overview(
                data: data, model: model, height: geo.size.height, go: { page = $0 },
                inspect: { instant, kind in
                  date = instant
                  period = .day
                  flow = kind
                  page = .electricity
                }, customise: { customising = true })
            case .insights: Insights(data: data)
            case .devices:
              SettingsLink { Label("Local feed settings…", systemImage: "gearshape") }
              SiteCard(data: data, model: model).panel()
              SiteHistory(data: data, model: model)
              DeviceList(data: data, go: { page = $0 })
            case .electricity:
              HStack {
                Text("Last seven completed UK days · supplier readings may be delayed")
                  .foregroundStyle(Palette.muted)
                Spacer()
                Button("Update meters", systemImage: "arrow.triangle.2.circlepath") {
                  Task {
                    await model.refreshMeters()
                    date = model.data?.latest ?? date
                  }
                }.disabled(model.updating)
              }
              Electricity(
                data: data, height: geo.size.height, date: $date, period: $period, flow: $flow)
            case .heating: Heating(data: data)
            case .tariffs: Tariffs(data: data)
            }
          }.padding(26).frame(maxWidth: 1520).frame(maxWidth: .infinity)
        }.id(page)
      }
    }.background(Palette.base).frame(minWidth: 1000, minHeight: 680).sheet(
      isPresented: $customising
    ) { Customise(model: model).preferredColorScheme(.dark) }
  }
}
