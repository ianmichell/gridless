import Foundation
import PluginAPI
import Testing
import WeatherPlugin

@Test func weatherUsesOnlyRoundedLocationAndNoCredentials() async throws {
  let api = Weather { request in
    let url = try #require(request.url)
    #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
    if url.host == "geocoding-api.open-meteo.com" {
      return Data(#"{"results":[{"name":"Demo","latitude":51.12345,"longitude":0.3678}]}"#.utf8)
    }
    #expect(url.host == "api.open-meteo.com")
    #expect(url.query?.contains("latitude=51.12") == true)
    #expect(url.query?.contains("longitude=0.37") == true)
    #expect(url.query?.contains("Demo") == false)
    return Data(
      """
      {"current":{"time":100,"temperature_2m":5.5,"relative_humidity_2m":74,"wind_speed_10m":7.8,"weather_code":3,"is_day":1},
      "daily":{"temperature_2m_min":[-1],"temperature_2m_max":[9.4]}}
      """.utf8)
  }
  await #expect(throws: ProviderError.invalidInput) { try await api.search("12345") }
  let locations = try await api.search("Demo")
  let place = try #require(locations.first)
  let result = try await api.current(at: place)
  #expect(result.low == -1)
  #expect(result.temperature == 5.5)
  let observation = try result.outdoorTemperature(deviceID: UUID())
  #expect(observation.origin == .estimated)
  #expect(observation.startUTC == 100)
  #expect(observation.quantity.unit == "°C")
  #expect(result.time.timeIntervalSince1970 == 100)
}
