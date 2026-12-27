import SwiftUI
import WeatherPlugin

struct Customise: View {
  @Bindable var model: LedgerModel
  @Environment(\.dismiss) private var dismiss
  @State private var town = ""
  @State private var results = [Weather.Place]()
  @State private var searching = false
  @State private var hint: String?

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      HStack {
        Text("Customise overview").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
      }
      Text("HOME CARDS").eyebrow()
      LazyVGrid(
        columns: [
          GridItem(.flexible(), alignment: .leading), GridItem(.flexible(), alignment: .leading),
        ], spacing: 12
      ) {
        ForEach(HomeCard.allCases) { card in
          Toggle(
            card.title,
            isOn: Binding(
              get: { !model.hidden.contains(card.rawValue) },
              set: { visible in
                if visible {
                  model.hidden.remove(card.rawValue)
                } else {
                  model.hidden.insert(card.rawValue)
                }
              }))
        }
      }
      Divider()
      Picker("Refresh sensors", selection: $model.frequency) {
        Text("Manual").tag(0)
        ForEach([5, 15, 30], id: \.self) { Text("Every \($0) minutes").tag($0) }
      }
      Text(
        "Reads grid demand and heating while the dashboard is open. Uses your saved credentials. Stops on a feed error."
      )
      .foregroundStyle(Palette.muted).font(.callout).fixedSize(horizontal: false, vertical: true)
      Divider()
      Text("WEATHER LOCATION").eyebrow()
      if let place = model.place {
        Label(place.title, systemImage: "mappin.and.ellipse").font(.headline)
      }
      HStack {
        TextField("UK town or city", text: $town).onSubmit { search() }
        Button("Find") { search() }.disabled(searching || town.count < 2 || model.fetchingWeather)
      }
      if let hint { Text(hint).font(.caption).foregroundStyle(Palette.muted) }
      if !results.isEmpty {
        ScrollView {
          VStack(alignment: .leading) {
            ForEach(results) { place in
              Button(place.title) {
                results = []
                Task { await model.choose(place) }
              }.buttonStyle(.borderless)
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.frame(height: 100)
      }
      Text(
        "Open-Meteo receives the town you search for and approximate coordinates for weather. GridLess stores outdoor estimates locally. No household readings are sent."
      )
      .font(.caption).foregroundStyle(Palette.muted).fixedSize(horizontal: false, vertical: true)
    }.padding(26).frame(width: 445).background(Palette.panel)
  }

  private func search() {
    guard !searching, !model.fetchingWeather else { return }
    let name = town.trimmingCharacters(in: .whitespaces)
    searching = true
    hint = nil
    Task {
      defer { searching = false }
      do {
        results = try await HomeFeeds.weather { try await $0.search(name) }
        hint = results.isEmpty ? "No UK towns found." : nil
      } catch {
        results = []
        hint = "Use a town name and check your connection."
      }
    }
  }
}
