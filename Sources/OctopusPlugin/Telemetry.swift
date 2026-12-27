import Foundation
import GridLessCore
import PluginAPI

/// Home Mini supplies instantaneous demand. Never turn it into a billed energy interval.
extension Octopus: PollPlugin {
  public func poll() async throws -> [Observation] {
    struct Result: Decodable {
      struct Entry: Decodable {
        let readAt: Date
        let demand: Double?
        enum CodingKeys: String, CodingKey { case readAt, demand }
        init(from decoder: Decoder) throws {
          let row = try decoder.container(keyedBy: CodingKeys.self)
          readAt = try row.decode(Date.self, forKey: .readAt)
          if let raw = try? row.decode(String.self, forKey: .demand) {
            guard let number = Double(raw), number.isFinite else { throw ProviderError.invalidPage }
            demand = number
          } else {
            demand = try row.decodeIfPresent(Double.self, forKey: .demand)
          }
        }
      }
      let smartMeterTelemetry: [Entry]
    }
    let token = try await sessionToken()
    let device = try await deviceID(token: token)
    let response: Result = try await graphql(
      """
      query GridDemand($device:String!) {
        smartMeterTelemetry(deviceId:$device) { readAt demand }
      }
      """, variables: ["device": device], token: token)
    guard let latest = response.smartMeterTelemetry.max(by: { $0.readAt < $1.readAt }),
      let watts = latest.demand
    else { throw ProviderError.invalidPage }
    return [
      try Observation(
        point: point, direction: .net,
        startUTC: Int64(latest.readAt.timeIntervalSince1970.rounded(.down)),
        quantity: .power(watts: watts))
    ]
  }
}
