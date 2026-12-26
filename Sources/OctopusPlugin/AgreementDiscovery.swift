import Foundation
import GridLessCore
import PluginAPI

private struct Agreements: Decodable {
  struct Viewer: Decodable { let accounts: [Account] }
  struct Account: Decodable { let properties: [Property]? }
  struct Property: Decodable { let electricityMeterPoints: [Point]? }
  struct Point: Decodable {
    struct Meter: Decodable { let serialNumber: String }
    let mpan: String
    let direction: String?
    let meters: [Meter]?
    let agreements: [Agreement]?
  }
  struct Agreement: Decodable {
    struct Tariff: Decodable { let tariffCode: String? }
    let isRevoked: Bool?
    let validFrom: Date?
    let validTo: Date?
    let tariff: Tariff?
  }
  let viewer: Viewer
}

extension Octopus: AgreementDiscoveryPlugin {
  // Fetch the minimum identifiers needed to match the local meter. No address, name or account number.
  private static let tariffQuery = """
    query GridLessAgreements {
      viewer { accounts { ... on AccountType {
        properties { electricityMeterPoints {
          mpan direction meters(includeInactive: true) { serialNumber }
          agreements(includeInactive: true) {
            isRevoked validFrom validTo
            tariff {
              ... on StandardTariff { tariffCode }
              ... on DayNightTariff { tariffCode }
              ... on ThreeRateTariff { tariffCode }
              ... on FourRateEvTariff { tariffCode }
              ... on HalfHourlyTariff { tariffCode }
              ... on PrepayTariff { tariffCode }
            }
          }
        } }
      } } }
    }
    """

  /// Exchange the saved key for a short-lived session, then read one unpaginated selection.
  /// Reject partial responses, unknown directions and ambiguous matches.
  public func discoverAgreements() async throws -> TariffHistory {
    let token = try await sessionToken()
    let response: Agreements = try await graphql(Self.tariffQuery, token: token)
    let points = response.viewer.accounts.flatMap { $0.properties ?? [] }
      .flatMap { $0.electricityMeterPoints ?? [] }
      .filter {
        $0.mpan == mpan && $0.meters?.contains(where: { $0.serialNumber == serial }) == true
      }
    guard points.count == 1, let point = points.first, let agreements = point.agreements else {
      throw ProviderError.invalidPage
    }
    let direction: FlowDirection
    switch point.direction {
    case "IMPORT": direction = .inbound
    case "EXPORT": direction = .outbound
    default: throw ProviderError.invalidPage
    }
    let history = try agreements.filter { $0.isRevoked != true }.map { item in
      guard let code = item.tariff?.tariffCode, let start = item.validFrom else {
        throw ProviderError.invalidPage
      }
      return try TariffAgreement(code: code, start: start, end: item.validTo)
    }
    guard !history.isEmpty else { throw ProviderError.invalidPage }
    return TariffHistory(direction: direction, agreements: history)
  }
}
