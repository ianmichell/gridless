import CryptoKit
import Foundation
import PluginAPI
import Security

/// Limit local reads to an explicit private IPv4 address. Never follow redirects.
public struct LocalEndpoint: Sendable {
  let address: String
  let fingerprint: String?

  public init(address: String, fingerprint: String? = nil) throws {
    let parts = address.split(separator: ".", omittingEmptySubsequences: false)
    let octets = parts.compactMap { UInt8($0) }
    guard octets.count == 4, octets.map(String.init).joined(separator: ".") == address,
      octets[0] == 10 || (octets[0] == 192 && octets[1] == 168)
        || (octets[0] == 172 && (16...31).contains(octets[1]))
    else { throw ProviderError.invalidInput }
    if let fingerprint {
      guard fingerprint.count == 64, fingerprint.allSatisfy({ $0.isHexDigit }) else {
        throw ProviderError.invalidInput
      }
    }
    self.address = address
    self.fingerprint = fingerprint?.lowercased()
  }

  func request(_ path: String, token: String? = nil, login: Data? = nil) async throws -> Data {
    let scheme = fingerprint == nil ? "http" : "https"
    guard let url = URL(string: scheme + "://" + address + path),
      fingerprint != nil || (path == "/api/1/vitals" && login == nil && token == nil)
    else { throw ProviderError.invalidInput }
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = nil
    config.urlCredentialStorage = nil
    config.urlCache = nil
    config.timeoutIntervalForResource = 6
    let session = URLSession(
      configuration: config, delegate: LocalTrust(pin: fingerprint), delegateQueue: nil)
    defer { session.invalidateAndCancel() }
    var req = URLRequest(url: url)
    if let login {
      req.httpMethod = "POST"
      req.httpBody = login
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    }
    if let token { req.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
    let (bytes, response) = try await session.bytes(for: req)
    guard let http = response as? HTTPURLResponse else { throw ProviderError.transport }
    guard http.statusCode == 200 else {
      throw ProviderError.http(
        http.statusCode, retryAfter: http.value(forHTTPHeaderField: "Retry-After"))
    }
    var data = Data()
    for try await byte in bytes {
      guard data.count < 131072 else { throw ProviderError.invalidPage }
      data.append(byte)
    }
    return data
  }
}

private final class LocalTrust: NSObject, URLSessionTaskDelegate {
  let pin: String?
  init(pin: String?) { self.pin = pin }

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest
  ) async -> URLRequest? { nil }

  func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge) async
    -> (URLSession.AuthChallengeDisposition, URLCredential?)
  {
    guard let pin, let trust = challenge.protectionSpace.serverTrust,
      let chain = SecTrustCopyCertificateChain(trust) as? [SecCertificate], let leaf = chain.first,
      SHA256.hash(data: SecCertificateCopyData(leaf) as Data).map({ String(format: "%02x", $0) })
        .joined() == pin
    else { return (.cancelAuthenticationChallenge, nil) }
    return (.useCredential, URLCredential(trust: trust))
  }
}
