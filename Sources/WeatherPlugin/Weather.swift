import Foundation
import GridLessCore
import GridLessHTTP
import PluginAPI

/// Public, town-level weather with no dependency on energy connections.
public struct Weather: Plugin {
  public static let discriminator = "open-meteo"
  private let fetch: HTTPClient.Fetch
  public init(fetch: @escaping HTTPClient.Fetch = HTTPClient().fetch) { self.fetch = fetch }

  public struct Place: Codable, Equatable, Sendable, Identifiable {
    public let name: String
    public let admin2: String?
    public let latitude: Double
    public let longitude: Double
    public var id: String { "\(latitude),\(longitude)" }
    public var title: String { [name, admin2].compactMap { $0 }.joined(separator: ", ") }
  }

  public struct Report: Codable, Sendable {
    public let time: Date
    public let temperature: Double
    public let humidity: Int
    public let code: Int
    public let wind: Double
    public let low: Double
    public let high: Double
    public let daylight: Bool
  }

  /// Ask the user to select among UK towns with the same name.
  public func search(_ town: String) async throws -> [Place] {
    struct Page: Decodable { let results: [Place]? }
    guard (2...80).contains(town.count), town.allSatisfy({ $0.isLetter || " -.'".contains($0) }),
      let url = URL(string: "https://geocoding-api.open-meteo.com/v1/search")
    else { throw ProviderError.invalidInput }
    let request = URLRequest(
      url: url.appending(queryItems: [
        .init(name: "name", value: town), .init(name: "count", value: "8"),
        .init(name: "countryCode", value: "GB"),
      ]))
    return try JSONDecoder().decode(Page.self, from: await fetch(request)).results ?? []
  }

  /// UTC Unix seconds identify the forecast observation. UK dates define daily bounds.
  public func current(at place: Place) async throws -> Report {
    struct Payload: Decodable {
      struct Now: Decodable {
        enum CodingKeys: String, CodingKey {
          case time = "time"
          case temperature2m = "temperature_2m"
          case relativeHumidity2m = "relative_humidity_2m"
          case weatherCode = "weather_code"
          case windSpeed10m = "wind_speed_10m"
          case isDay = "is_day"
        }
        let time: Int64
        let temperature2m: Double
        let relativeHumidity2m: Int
        let weatherCode: Int
        let windSpeed10m: Double
        let isDay: Int
      }
      struct Daily: Decodable {
        enum CodingKeys: String, CodingKey {
          case temperature2mMin = "temperature_2m_min"
          case temperature2mMax = "temperature_2m_max"
        }
        let temperature2mMin: [Double]
        let temperature2mMax: [Double]
      }
      let current: Now
      let daily: Daily
    }
    guard let url = URL(string: "https://api.open-meteo.com/v1/forecast") else {
      throw ProviderError.invalidInput
    }
    let request = URLRequest(
      url: url.appending(queryItems: [
        .init(name: "latitude", value: String((place.latitude * 100).rounded() / 100)),
        .init(name: "longitude", value: String((place.longitude * 100).rounded() / 100)),
        .init(
          name: "current",
          value: "temperature_2m,relative_humidity_2m,weather_code,wind_speed_10m,is_day"),
        .init(name: "daily", value: "temperature_2m_min,temperature_2m_max"),
        .init(name: "forecast_days", value: "1"), .init(name: "wind_speed_unit", value: "mph"),
        .init(name: "timezone", value: "Europe/London"),
        .init(name: "timeformat", value: "unixtime"),
      ]))
    let payload = try JSONDecoder().decode(Payload.self, from: await fetch(request))
    let now = payload.current
    guard let low = payload.daily.temperature2mMin.first,
      let high = payload.daily.temperature2mMax.first,
      low <= high, (0...100).contains(now.relativeHumidity2m)
    else { throw ProviderError.invalidPage }
    return Report(
      time: Date(timeIntervalSince1970: Double(now.time)), temperature: now.temperature2m,
      humidity: now.relativeHumidity2m, code: now.weatherCode, wind: now.windSpeed10m,
      low: low, high: high, daylight: now.isDay == 1)
  }
}

extension Weather.Report {
  /// Current model output is an estimate, never a physical outdoor sensor or a future forecast.
  public func outdoorTemperature(deviceID: UUID) throws -> Observation {
    guard temperature >= -273.15, let stamp = Int64(exactly: time.timeIntervalSince1970) else {
      throw ProviderError.invalidPage
    }
    return try Observation(
      point: MeasurementPoint(
        device: Device(id: deviceID, category: "weather"), channel: "outdoor-air"),
      startUTC: stamp, quantity: Quantity(.temperature, value: temperature), origin: .estimated)
  }
}
