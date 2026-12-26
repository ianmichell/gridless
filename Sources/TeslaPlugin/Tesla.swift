import Foundation
import GridLessCore
import GridLessHTTP
import PluginAPI

/// EU energy-site telemetry. This adapter has no vehicle or command endpoints.
public struct Tesla: PollPlugin {
  public static let discriminator = "tesla"
  private let point: MeasurementPoint
  private let site: UInt64
  private let token: @Sendable () async throws -> String
  private let fetch: HTTPClient.Fetch

  public init(
    point: MeasurementPoint, site: UInt64, token: @escaping @Sendable () async throws -> String,
    fetch: @escaping HTTPClient.Fetch = HTTPClient().fetch
  ) {
    self.point = point
    self.site = site
    self.token = token
    self.fetch = fetch
  }

  private struct Status: Decodable {
    struct Payload: Decodable {
      enum CodingKeys: String, CodingKey {
        case timestamp
        case loadPower = "load_power"
      }
      let timestamp: String
      let loadPower: Double
    }
    let response: Payload
  }

  /// Preserve the raw read for diagnostics in memory only.
  public func siteStatus() async throws -> Data {
    let token = try await token()
    guard site > 0, !token.isEmpty, !token.contains(where: { $0.isWhitespace }),
      let url = URL(
        string: "https://fleet-api.prd.eu.vn.cloud.tesla.com/api/1/energy_sites/\(site)/live_status"
      )
    else { throw ProviderError.invalidInput }
    var request = URLRequest(url: url)
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    return try await fetch(request)
  }

  /// Read instantaneous site load in watts. Never infer energy from a single sample.
  public func poll() async throws -> [Observation] {
    let payload = try JSONDecoder().decode(Status.self, from: await siteStatus()).response
    let parser = ISO8601DateFormatter()
    parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard
      let time = parser.date(from: payload.timestamp)
        ?? ISO8601DateFormatter().date(from: payload.timestamp)
    else { throw ProviderError.invalidPage }
    return [
      try Observation(
        point: point, direction: .inbound,
        startUTC: Int64(time.timeIntervalSince1970.rounded(.down)),
        quantity: .power(watts: payload.loadPower))
    ]
  }
}
