import Foundation
import GridLessCore
import GridLessHTTP
import PluginAPI

/// EU energy-site telemetry. This adapter has no vehicle or command endpoints.
public struct Tesla: PollPlugin {
  public static let discriminator = "tesla"
  let point: MeasurementPoint
  private let loadOnly: Bool
  private let chargerOnly: Bool
  private let site: UInt64
  private let token: @Sendable () async throws -> String
  private let fetch: HTTPClient.Fetch

  public init(
    point: MeasurementPoint, site: UInt64, loadOnly: Bool = false, chargerOnly: Bool = false,
    token: @escaping @Sendable () async throws -> String,
    fetch: @escaping HTTPClient.Fetch = HTTPClient().fetch
  ) {
    self.point = point
    self.site = site
    self.loadOnly = loadOnly
    self.chargerOnly = chargerOnly
    self.token = token
    self.fetch = fetch
  }

  private struct Status: Decodable {
    struct Payload: Decodable {
      enum CodingKeys: String, CodingKey {
        case timestamp
        case solar = "solar_power"
        case grid = "grid_power"
        case battery = "battery_power"
        case charge = "percentage_charged"
        case loadPower = "load_power"
      }
      let timestamp: String
      let loadPower: Double?
      let solar: Double?
      let grid: Double?
      let battery: Double?
      let charge: Double?
    }
    let response: Payload
  }

  /// Preserve the raw read for diagnostics in memory only.
  public func siteStatus() async throws -> Data {
    try await siteRead("live_status", query: [])
  }

  func siteRead(_ endpoint: String, query: [URLQueryItem]) async throws -> Data {
    let token = try await token()
    guard site > 0, !token.isEmpty, !token.contains(where: { $0.isWhitespace }),
      let url = URL(
        string: "https://fleet-api.prd.eu.vn.cloud.tesla.com/api/1/energy_sites/\(site)/\(endpoint)"
      )
    else { throw ProviderError.invalidInput }
    var request = URLRequest(url: query.isEmpty ? url : url.appending(queryItems: query))
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    return try await fetch(request)
  }

  /// Read one site snapshot. Missing channels are never filled with zero. Never infer energy from a single sample.
  public func poll() async throws -> [Observation] {
    if chargerOnly { return try await chargerPower() }
    let payload = try JSONDecoder().decode(Status.self, from: await siteStatus()).response
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard
      let time = parser.date(from: payload.timestamp)
        ?? ISO8601DateFormatter().date(from: payload.timestamp)
    else { throw ProviderError.invalidPage }
    let stamp = Int64(time.timeIntervalSince1970.rounded(.down))
    var rows = [Observation]()
    if let load = payload.loadPower {
      rows.append(
        try Observation(
          point: point, direction: .inbound, startUTC: stamp, quantity: .power(watts: load)))
    }
    if !loadOnly {
      // Keep a stable logical site device. Do not invent individual inverter or pack IDs.
      func append(_ channel: String, _ value: Double?, charge: Bool = false) throws {
        guard let value else { return }
        let location = try MeasurementPoint(device: point.device, channel: channel)
        rows.append(
          try Observation(
            point: location, direction: charge ? nil : .net,
            startUTC: stamp,
            quantity: charge ? Quantity(.stateOfCharge, value: value) : .power(watts: value)))
      }
      try append("solar", payload.solar)
      try append("site-grid", payload.grid)
      try append("battery", payload.battery)
      try append("battery", payload.charge, charge: true)
    }
    guard !rows.isEmpty else { throw ProviderError.invalidPage }
    return rows
  }
}
