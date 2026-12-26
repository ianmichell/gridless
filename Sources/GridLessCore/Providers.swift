import Foundation

public enum ProviderError: Error, Equatable {
  case invalidInput, transport
  case http(Int, retryAfter: String?)
  case invalidPage
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}

public struct Providers: Sendable {
  typealias Fetch = @Sendable (URLRequest) async throws -> Data
  let fetch: Fetch
  init(fetch: @escaping Fetch) { self.fetch = fetch }

  public init() {
    let config = URLSessionConfiguration.ephemeral
    config.urlCache = nil
    config.urlCredentialStorage = nil
    config.httpShouldSetCookies = false
    let session = URLSession(configuration: config)
    fetch = { request in
      let result: (Data, URLResponse)
      do { result = try await session.data(for: request, delegate: NoRedirect()) } catch {
        try Task.checkCancellation()
        throw ProviderError.transport
      }
      guard let http = result.1 as? HTTPURLResponse else { throw ProviderError.transport }
      guard http.statusCode == 200 else {
        throw ProviderError.http(
          http.statusCode, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
      }
      return result.0
    }
  }

  public func teslaSiteStatus(site: UInt64, token: String) async throws -> Data {
    guard site > 0, !token.isEmpty, !token.contains(where: { $0.isWhitespace }) else {
      throw ProviderError.invalidInput
    }
    var request = URLRequest(
      url: URL(
        string: "https://fleet-api.prd.eu.vn.cloud.tesla.com/api/1/energy_sites/\(site)/live_status"
      )!)
    request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
    return try await fetch(request)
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

  public func imports(
    mpan: String, serial: String, apiKey: String, source: UUID,
    window: Range<Int64>
  ) async throws -> [Reading] {
    guard mpan.count == 13, mpan.allSatisfy({ $0.isASCII && $0.isNumber }),
      !serial.isEmpty,
      serial.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }),
      !apiKey.isEmpty, !window.isEmpty, window.lowerBound >= 0,
      window.lowerBound % 1800 == 0, window.upperBound % 1800 == 0,
      window.count <= 31 * 86400
    else { throw ProviderError.invalidInput }
    let path = "/v1/electricity-meter-points/\(mpan)/meters/\(serial)/consumption/"
    let host = "api.oegb-kraken.energy"
    func stamp(_ time: Int64) -> String {
      Date(timeIntervalSince1970: Double(time)).ISO8601Format()
    }
    var url = URL(string: "https://\(host)\(path)")!.appending(queryItems: [
      .init(name: "period_from", value: stamp(window.lowerBound)),
      .init(name: "period_to", value: stamp(window.upperBound)),
      .init(name: "order_by", value: "period"), .init(name: "page_size", value: "100"),
    ])
    let formatter = ISO8601DateFormatter()
    var readings = [Reading]()
    var seen = Set<URL>()
    while seen.count < 32 && seen.insert(url).inserted {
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
          readings.append(
            try Reading(
              provider: .octopus, source: source, flow: .gridImport,
              startUTC: epoch, quantity: .energy(wh: item.consumption * 1000, seconds: 1800)))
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
