import Foundation
import GridLessCore
import PluginAPI

/// Plug state is independent of current. Local single-phase power is an estimate.
public struct WallConnector: Plugin {
  public static let discriminator = "wall-connector"
  let endpoint: LocalEndpoint
  public init(endpoint: LocalEndpoint) { self.endpoint = endpoint }

  public struct Vitals: Decodable, Sendable {
    public let connected: Bool
    let volts: Double?
    let amps: Double?
    enum CodingKeys: String, CodingKey {
      case connected = "vehicle_connected"
      case volts = "grid_v"
      case amps = "vehicle_current_a"
    }
    public var estimatedWatts: Double? {
      guard connected else { return nil }
      guard let volts, let amps, volts > 0, amps >= 0, (volts * amps).isFinite else { return nil }
      return volts * amps
    }
  }
  public func read() async throws -> Vitals {
    try JSONDecoder().decode(Vitals.self, from: await endpoint.request("/api/1/vitals"))
  }
}

/// Local gateway session. No Fleet credentials or cloud calls.
public actor Powerwall: PollPlugin {
  public static let discriminator = "powerwall-local"
  let endpoint: LocalEndpoint
  let device: Device
  let login: @Sendable () async throws -> (String, String)
  private var token: String?

  public init(
    endpoint: LocalEndpoint, id: UUID,
    login: @escaping @Sendable () async throws -> (String, String)
  ) {
    self.endpoint = endpoint
    device = Device(id: id, category: "distribution")
    self.login = login
  }

  public func poll() async throws -> [Observation] {
    struct Session: Decodable { let token: String }
    if token == nil {
      let (email, password) = try await login()
      let body = try JSONEncoder().encode([
        "username": "customer", "password": password, "email": email, "force_sm_off": "false",
      ])
      let bytes = try await endpoint.request("/api/login/Basic", login: body)
      token = try JSONDecoder().decode(Session.self, from: bytes).token
    }
    guard let token, !token.isEmpty else { throw ProviderError.invalidInput }
    let meters = try await endpoint.request("/api/meters/aggregates", token: token)
    let charge = try await endpoint.request("/api/system_status/soe", token: token)
    return try Self.decode(
      meters, charge: charge, device: device, time: Int64(Date().timeIntervalSince1970))
  }

  static func decode(_ meters: Data, charge: Data, device: Device, time: Int64) throws
    -> [Observation]
  {
    struct Meter: Decodable {
      let power: Double?
      enum CodingKeys: String, CodingKey { case power = "instant_power" }
    }
    struct Status: Decodable { let percentage: Double }
    let readings = try JSONDecoder().decode([String: Meter].self, from: meters)
    let level = try JSONDecoder().decode(Status.self, from: charge).percentage
    var result = [Observation]()
    for key in ["site", "solar", "load", "battery"] {
      guard let power = readings[key]?.power else { continue }
      let point = try MeasurementPoint(device: device, channel: key == "site" ? "site-grid" : key)
      result.append(
        try Observation(
          point: point, direction: key == "load" ? .inbound : .net, startUTC: time,
          quantity: .power(watts: power)))
    }
    guard !result.isEmpty else { throw ProviderError.invalidPage }
    result.append(
      try Observation(
        point: MeasurementPoint(device: device, channel: "battery"), startUTC: time,
        quantity: Quantity(.stateOfCharge, value: level)))
    return result
  }
}
