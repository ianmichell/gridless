/// Distinct published prices may apply concurrently to different loads.
public enum RateBand: String, Codable, Sendable, CaseIterable {
  case standard, day, night
  case vehiclePeak = "ev-device-peak"
  case vehicleOffPeak = "ev-device-off-peak"
}
