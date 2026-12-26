import Foundation
import GridLessCore
import GridLessHTTP
import PluginAPI

/// Read-only UK electricity consumption or export for one meter.
public struct Octopus: PullPlugin {
  public static let discriminator = "octopus"
  private let point: MeasurementPoint
  public enum Scope: Sendable { case sample, week }
  private let direction: FlowDirection
  private let scope: Scope
  private let pageLimit: Int
  let mpan: String
  let serial: String
  let apiKey: @Sendable () async throws -> String
  let fetch: HTTPClient.Fetch

  public init(
    point: MeasurementPoint, direction: FlowDirection = .inbound, scope: Scope = .sample,
    pageLimit: Int = 1, mpan: String, serial: String,
    apiKey: @escaping @Sendable () async throws -> String,
    fetch: @escaping HTTPClient.Fetch = HTTPClient().fetch
  ) {
    self.point = point
    self.direction = direction
    self.scope = scope
    self.pageLimit = scope == .week ? 1 : min(2, pageLimit)
    self.mpan = mpan
    self.serial = serial
    self.apiKey = apiKey
    self.fetch = fetch
  }
  private struct Page: Decodable {
    let next: String?
    let results: [Sample]
    struct Sample: Decodable {
      enum CodingKeys: String, CodingKey {
        case intervalStart = "interval_start"
        case intervalEnd = "interval_end"
        case consumption
      }
      let intervalStart: String
      let intervalEnd: String
      let consumption: Double
    }
  }

  /// Validate identifiers before reading any credential or constructing a request.
  public static func validMeter(mpan: String, serial: String) -> Bool {
    mpan.count == 13 && mpan.allSatisfy({ $0.isASCII && $0.isNumber })
      && !serial.isEmpty
      && serial.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") })
  }

  /// Reject clear clipboard mistakes without assuming a particular key prefix or length.
  public static func plausibleKey(_ key: String, mpan: String, serial: String) -> Bool {
    !key.isEmpty && key != mpan && key != serial && !key.contains(":")
      && !key.contains(where: { $0.isWhitespace || $0.isNewline })
  }

  /// Fetch up to one UTC day or seven UK days of half-hour totals, converting kWh to Wh.
  public func pull(_ window: Range<Int64>) async throws -> [Observation] {
    guard Self.validMeter(mpan: mpan, serial: serial), !window.isEmpty, window.lowerBound >= 0,
      window.lowerBound % 1800 == 0, window.upperBound % 1800 == 0,
      direction != .net, window.count <= (scope == .week ? 7 * 86400 + 3600 : 86400)
    else { throw ProviderError.invalidInput }
    let apiKey = try await apiKey()
    guard Self.plausibleKey(apiKey, mpan: mpan, serial: serial) else {
      throw ProviderError.invalidInput
    }
    let path = "/v1/electricity-meter-points/\(mpan)/meters/\(serial)/consumption/"
    let host = "api.oegb-kraken.energy"
    func stamp(_ time: Int64) -> String {
      Date(timeIntervalSince1970: Double(time)).ISO8601Format()
    }
    guard let base = URL(string: "https://\(host)\(path)") else { throw ProviderError.invalidInput }
    var url = base.appending(queryItems: [
      .init(name: "period_from", value: stamp(window.lowerBound)),
      .init(name: "period_to", value: stamp(window.upperBound)),
      .init(name: "order_by", value: "period"),
      .init(name: "page_size", value: scope == .week ? "340" : "100"),
    ])
    let formatter = ISO8601DateFormatter()
    var readings = [Observation]()
    var intervals = Set<Int64>()
    var seen = Set<URL>()
    while seen.count < pageLimit && seen.insert(url).inserted {
      var request = URLRequest(url: url)
      request.setValue(
        "Basic " + Data((apiKey + ":").utf8).base64EncodedString(),
        forHTTPHeaderField: "Authorization")
      let page = try JSONDecoder().decode(Page.self, from: await fetch(request))
      for item in page.results {
        guard let start = formatter.date(from: item.intervalStart),
          let end = formatter.date(from: item.intervalEnd),
          end.timeIntervalSince(start) == 1800,
          let epoch = Int64(exactly: start.timeIntervalSince1970), epoch % 1800 == 0
        else { throw ProviderError.invalidPage }
        if window.contains(epoch) {
          guard intervals.insert(epoch).inserted else { throw ProviderError.invalidPage }
          readings.append(
            try Observation(
              point: point, direction: direction,
              startUTC: epoch, quantity: .energy(kilowattHours: item.consumption, seconds: 1800)))
        }
      }
      guard let next = page.next else { return readings }
      guard let link = URL(string: next), link.scheme == "https", link.host == host,
        link.port == nil, link.user == nil, link.password == nil, link.path == url.path
      else { throw ProviderError.invalidPage }
      url = link
    }
    throw ProviderError.invalidPage
  }
}
