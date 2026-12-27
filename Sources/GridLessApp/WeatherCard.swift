import SwiftUI
import WeatherPlugin

struct WeatherCard: View {
  let model: LedgerModel
  let customise: () -> Void

  var body: some View {
    VStack(alignment: .leading, spacing: 14) {
      CardHeader(
        title: model.place?.title ?? "Local weather", icon: "location.fill", tint: Palette.blue,
        action: customise)
      Spacer()
      if let report = model.weather {
        let condition = report.condition
        HStack {
          VStack(alignment: .leading) {
            Text(String(format: "%.1f°C", report.temperature)).font(
              .system(size: 38, weight: .medium, design: .rounded))
            Text(condition.title).foregroundStyle(Palette.blue)
          }
          Spacer()
          Image(systemName: condition.symbol).symbolRenderingMode(.multicolor).font(
            .system(size: 50)
          ).shadow(color: Palette.blue.opacity(0.36), radius: 18)
        }
        Text(String(format: "High %.1f°   Low %.1f°", report.high, report.low))
        HStack {
          Label("\(report.humidity)%", systemImage: "humidity")
          Spacer()
          Label(String(format: "%.1f mph", report.wind), systemImage: "wind")
        }.foregroundStyle(Palette.muted)
      } else if model.place == nil {
        Button("Choose a town", action: customise)
      } else if model.fetchingWeather {
        ProgressView()
      }
      if let error = model.weatherError { Button(error) { Task { await model.updateWeather() } } }
      Spacer()
      HStack {
        Link("Open-Meteo", destination: URL(string: "https://open-meteo.com/")!)
        Spacer()
        if let report = model.weather { Text(report.time.uk("d MMM · HH:mm")) }
      }.font(.caption).foregroundStyle(Palette.muted)
    }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        LinearGradient(
          colors: [Palette.blue.opacity(0.22), .clear], startPoint: .topTrailing,
          endPoint: .bottomLeading)
      )
      .task(id: model.place?.id) { await model.updateWeather() }
  }
}

extension Weather.Report {
  var condition: (title: String, symbol: String) {
    switch code {
    case 0: ("Clear", daylight ? "sun.max.fill" : "moon.stars.fill")
    case 1, 2: ("Partly cloudy", daylight ? "cloud.sun.fill" : "cloud.moon.fill")
    case 3: ("Overcast", "cloud.fill")
    case 45, 48: ("Fog", "cloud.fog.fill")
    case 51...57: ("Drizzle", "cloud.drizzle.fill")
    case 61...67, 80...82: ("Rain", "cloud.rain.fill")
    case 71...77, 85, 86: ("Snow", "cloud.snow.fill")
    case 95...99: ("Thunderstorms", "cloud.bolt.rain.fill")
    default: ("Local forecast", "cloud")
    }
  }
}
