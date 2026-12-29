import AppKit
import SwiftUI

/// A desktop dashboard with a menu bar companion. Network reads are opt-in per feed.
@main
struct GridLessApp: App {
  @Environment(\.openSettings) private var openSettings
  @State private var model = LedgerModel()
  var body: some Scene {
    MenuBarExtra("GridLess", systemImage: "bolt.house.fill") {
      MenuPanel(model: model)
        .task { await model.reload() }
    }.menuBarExtraStyle(.window)

    Settings {
      LocalFeedSettings(feeds: model.localFeeds).frame(width: 540)
    }

    Window("GridLess", id: "dashboard") {
      Group {
        if let data = model.data {
          Dashboard(data: data, model: model, focus: model.focus)
            .id(model.navigation)
        } else {
          Loading(model: model).frame(width: 940, height: 690).background(Palette.base)
        }
      }.preferredColorScheme(.dark).tint(Palette.mint)
        .onAppear {
          if CommandLine.arguments.contains("--show-settings") { openSettings() }
        }
        .task { if model.data == nil { await model.reload() } }
        .task(id: model.frequency) { await model.schedule() }
    }.defaultSize(width: 1280, height: 880).windowResizability(.contentMinSize)
  }
}

struct Loading: View {
  let model: LedgerModel
  var body: some View {
    VStack(spacing: 16) {
      if let message = model.message {
        Text(message).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        Button("Reload") { Task { await model.reload() } }
      } else {
        ProgressView().controlSize(.small)
      }
    }.frame(maxWidth: .infinity, minHeight: 120)
  }
}
