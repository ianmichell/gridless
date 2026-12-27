import Foundation
import PluginAPI

extension Octopus {
  private struct Inventory: Decodable {
    struct Viewer: Decodable { let accounts: [Account] }
    struct Account: Decodable {
      let number: String?
      let properties: [Property]?
    }
    struct Property: Decodable { let electricityMeterPoints: [Point]? }
    struct Point: Decodable {
      struct Meter: Decodable {
        struct Smart: Decodable { let deviceId: String }
        let serialNumber: String
        let smartImportElectricityMeter: Smart?
      }
      let mpan: String
      let direction: String?
      let meters: [Meter]?
    }
    let viewer: Viewer
  }

  /// Identify a property using both the configured import point and the active physical meter.
  private func property(token: String, includeDevice: Bool = false) async throws -> (
    String, [Inventory.Point]
  ) {
    let response: Inventory = try await graphql(
      """
      query GridLessProperty {
        viewer { accounts { ... on AccountType {
          number properties { electricityMeterPoints {
            mpan direction meters(includeInactive:false) { serialNumber \(includeDevice ? "smartImportElectricityMeter { deviceId }":"") }
          } }
        } } }
      }
      """, token: token)
    var matches = [(String, [Inventory.Point])]()
    for account in response.viewer.accounts {
      guard let number = account.number, number.hasPrefix("A-") else { continue }
      for property in account.properties ?? [] {
        let points = property.electricityMeterPoints ?? []
        if points.contains(where: {
          $0.direction == "IMPORT" && $0.mpan == mpan
            && $0.meters?.contains(where: { $0.serialNumber == serial }) == true
        }) {
          matches.append((number, points))
        }
      }
    }
    guard matches.count == 1, let match = matches.first else { throw ProviderError.invalidPage }
    return match
  }

  func deviceID(token: String) async throws -> String {
    let ids = try await property(token: token, includeDevice: true).1.filter {
      $0.mpan == mpan && $0.direction == "IMPORT"
    }
    .flatMap { $0.meters ?? [] }.filter { $0.serialNumber == serial }.compactMap {
      $0.smartImportElectricityMeter?.deviceId
    }
    guard ids.count == 1, let id = ids.first, !id.isEmpty else { throw ProviderError.invalidPage }
    return id
  }

  func resolvedAccount(_ supplied: String, token: String) async throws -> String {
    if !supplied.isEmpty { return supplied }
    return try await property(token: token).0
  }

  /// Only pair the same physical meter. Separate export hardware requires manual setup.
  public func pairedExport() async throws -> String? {
    let token = try await sessionToken()
    let points = try await property(token: token).1.filter {
      $0.direction == "EXPORT" && $0.mpan != mpan
        && $0.meters?.contains(where: { $0.serialNumber == serial }) == true
    }
    guard points.count <= 1 else { throw ProviderError.invalidPage }
    guard let match = points.first else { return nil }
    guard Self.validMeter(mpan: match.mpan, serial: serial) else { throw ProviderError.invalidPage }
    return match.mpan
  }
}
