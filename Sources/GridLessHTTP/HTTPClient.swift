import Foundation
import PluginAPI

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
    completionHandler: @escaping @Sendable (URLRequest?) -> Void
  ) {
    completionHandler(nil)
  }
}
public struct HTTPClient: Sendable {
  public typealias Fetch = @Sendable (URLRequest) async throws -> Data
  public let fetch: Fetch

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
}
