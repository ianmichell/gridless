import Foundation
import GridLessCore
import PluginAPI

extension Octopus: HeatPumpStatusPlugin {
  /// Read reported heat pump status only. No controls, vehicle state or inferred energy.
  public func heatPumpStatus(account: String) async throws -> [HeatPumpSnapshot] {
    struct Response: Decodable {
      struct Device: Decodable {
        let deviceType: String
        let name: String?
        let isSimulated: Bool?
        let status: Status?
      }
      let devices: [Device]
    }
    let token = try await sessionToken()
    let account = try await resolvedAccount(account, token: token)
    guard account.hasPrefix("A-"), account.count > 2,
      account.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
    else { throw ProviderError.invalidInput }
    let query = """
      query HeatPumpSnapshot($account: String!) {
        devices(accountNumber:$account) {
          deviceType
          ... on SmartFlexHeatPump {
            name
            isSimulated
            status {
              ... on SmartFlexHeatPumpStatus {
                activity { value timestamp }
                mode { value timestamp }
                currentTemperatures { zone value timestamp }
                targetTemperature { value timestamp }
              }
            }
          }
        }
      }
      """
    let result: Response = try await graphql(query, variables: ["account": account], token: token)
    return result.devices.filter { $0.deviceType == "HEAT_PUMPS" && $0.isSimulated == false }
      .map {
        ($0.status
          ?? Status(activity: nil, mode: nil, currentTemperatures: nil, targetTemperature: nil))
          .snapshot(name: $0.name)
      }
  }
}

private struct Status: Decodable, Sendable {
  struct Report<Value: Decodable & Sendable>: Decodable, Sendable {
    let timestamp: Date?
    let value: Value?
  }

  struct Temperature: Decodable, Sendable {
    let timestamp: Date?
    let value: Double?
    let zone: String?

    private enum CodingKeys: String, CodingKey { case timestamp, value, zone }

    /// Decimal values can arrive as either strings or JSON numbers.
    init(from decoder: Decoder) throws {
      let fields = try decoder.container(keyedBy: CodingKeys.self)
      timestamp = try fields.decodeIfPresent(Date.self, forKey: .timestamp)
      zone = try fields.decodeIfPresent(String.self, forKey: .zone)
      if let text = try? fields.decode(String.self, forKey: .value) {
        guard let degrees = Double(text), degrees.isFinite else { throw DataError.invalidReading }
        value = degrees
      } else {
        value = try fields.decodeIfPresent(Double.self, forKey: .value)
      }
    }
  }

  let activity: Report<String>?
  let mode: Report<String>?
  let currentTemperatures: [Temperature?]?
  let targetTemperature: Temperature?

  func snapshot(name: String?) -> HeatPumpSnapshot {
    HeatPumpSnapshot(
      name: name,
      activity: activity.map { .init(timestamp: $0.timestamp, value: $0.value) },
      mode: mode.map { .init(timestamp: $0.timestamp, value: $0.value) },
      zones: (currentTemperatures ?? []).compactMap { item in
        item.map { .init(name: $0.zone, celsius: .init(timestamp: $0.timestamp, value: $0.value)) }
      },
      targetCelsius: targetTemperature.map { .init(timestamp: $0.timestamp, value: $0.value) })
  }
}
