import Foundation
import GridLessCore
import PluginAPI

extension Tesla {
  private struct Charging: Decodable {
    struct Devices: Decodable {
      struct Connector: Decodable { let wallConnectorPower: Double? }
      struct Box: Decodable { let chargerPowerWatts: Double? }
      let wallConnectors: [Connector]?
      let wallBoxes: [Box]?
    }
    let response: Devices
  }

  /// Separate site-level sample. Ignore vehicle identifiers. Use receipt time because
  /// a common measurement timestamp is not guaranteed across connectors.
  func chargerPower() async throws -> [Observation] {
    let bytes = try await siteRead("charger_live_status", query: [])
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let devices = try decoder.decode(Charging.self, from: bytes).response
    let readings =
      (devices.wallConnectors ?? []).map(\.wallConnectorPower)
      + (devices.wallBoxes ?? []).map(\.chargerPowerWatts)
    let watts = readings.compactMap { $0 }
    guard !watts.isEmpty, watts.count == readings.count else { throw ProviderError.invalidPage }
    let channel = try MeasurementPoint(device: point.device, channel: "ev-charging")
    return [
      try Observation(
        point: channel, direction: .net,
        startUTC: Int64(Date().timeIntervalSince1970), quantity: .power(watts: watts.reduce(0, +)),
        origin: watts.count > 1 ? .derived : .measured)
    ]
  }
}
