import Foundation
import GridLessCore
import PluginAPI

private struct Account: Decodable {
  struct Property: Decodable {
    let electricityMeterPoints: [Point]
  }
  struct Point: Decodable {
    struct Meter: Decodable { let serialNumber: String }
    struct Agreement: Decodable {
      let tariffCode: String
      let validFrom: Date
      let validTo: Date?
    }
    let mpan: String
    let meters: [Meter]
    let isExport: Bool
    let agreements: [Agreement]
  }
  let properties: [Property]
}

func tariffDecoder() -> JSONDecoder {
  let decoder = JSONDecoder()
  decoder.keyDecodingStrategy = .convertFromSnakeCase
  decoder.dateDecodingStrategy = .custom { input in
    let text = try input.singleValueContainer().decode(String.self)
    let parser = ISO8601DateFormatter()
    if let date = parser.date(from: text) { return date }
    parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    guard let date = parser.date(from: text) else { throw ProviderError.invalidPage }
    return date
  }
  return decoder
}

extension Octopus: TariffPlugin {
  /// One private account request. Match the configured MPAN and meter, never infer direction.
  public func agreements(account: String) async throws -> TariffHistory {
    guard account.hasPrefix("A-"), account.count > 2,
      account.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }),
      let url = URL(string: "https://api.oegb-kraken.energy/v1/accounts/\(account)/")
    else { throw ProviderError.invalidInput }
    let key = try await apiKey()
    guard Self.plausibleKey(key, mpan: mpan, serial: serial) else {
      throw ProviderError.invalidInput
    }
    var request = URLRequest(url: url)
    request.setValue(
      "Basic " + Data((key + ":").utf8).base64EncodedString(), forHTTPHeaderField: "Authorization")
    let result = try tariffDecoder().decode(Account.self, from: await fetch(request))
    let matches = result.properties.flatMap(\.electricityMeterPoints).filter {
      $0.mpan == mpan && $0.meters.contains { $0.serialNumber == serial }
    }
    guard matches.count == 1, let point = matches.first else { throw ProviderError.invalidPage }
    return try TariffHistory(
      direction: point.isExport ? .outbound : .inbound,
      agreements: point.agreements.map {
        try TariffAgreement(code: $0.tariffCode, start: $0.validFrom, end: $0.validTo)
      })
  }

  /// Published VAT-inclusive electricity prices in pence/kWh. No account credentials.
  public func rates(code: String, window: Range<Int64>) async throws -> [TariffPeriod] {
    try await rates(code: code, window: window, band: .standard)
  }

  /// Each publication describes one band. Its validity dates do not define daily switching times.
  public func rates(code: String, window: Range<Int64>, band: RateBand) async throws
    -> [TariffPeriod]
  {
    struct Page: Decodable {
      struct Price: Decodable {
        let validFrom: Date
        let validTo: Date?
        let valueIncVat: Decimal
        let valueExcVat: Decimal?
      }
      let next: String?
      let results: [Price]
    }
    let parts = code.split(separator: "-")
    guard parts.count >= 4, parts[0] == "E", parts.last?.count == 1,
      code.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }),
      !window.isEmpty, window.lowerBound >= 0, window.count <= 7 * 86400 + 3600
    else { throw ProviderError.invalidInput }
    let product = parts.dropFirst(2).dropLast().joined(separator: "-")
    let path = "/v1/products/\(product)/electricity-tariffs/\(code)/\(band.rawValue)-unit-rates/"
    guard let base = URL(string: "https://api.oegb-kraken.energy" + path) else {
      throw ProviderError.invalidInput
    }
    let url = base.appending(queryItems: [
      .init(
        name: "period_from",
        value: Date(timeIntervalSince1970: Double(window.lowerBound)).ISO8601Format()),
      .init(
        name: "period_to",
        value: Date(timeIntervalSince1970: Double(window.upperBound)).ISO8601Format()),
      .init(name: "page_size", value: "340"),
    ])
    let page = try tariffDecoder().decode(Page.self, from: await fetch(URLRequest(url: url)))
    guard page.next == nil else { throw ProviderError.invalidPage }
    return try page.results.map {
      try TariffPeriod(
        code: code, start: $0.validFrom, end: $0.validTo, pencePerKWh: $0.valueIncVat,
        excludingVATPencePerKWh: $0.valueExcVat)
    }.sorted { $0.start < $1.start }
  }
}
