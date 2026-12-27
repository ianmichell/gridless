import Foundation
import GridLessHTTP
import PluginAPI

/// EU Fleet API onboarding. Partner credentials are needed only during initial setup.
public struct FleetLogin: Sendable {
  public static let redirect = "http://localhost:8765/callback"
  private static let region = "https://fleet-api.prd.eu.vn.cloud.tesla.com"
  private static let scope = "openid offline_access energy_device_data"
  private let fetch: HTTPClient.Fetch

  public init(fetch: @escaping HTTPClient.Fetch = HTTPClient().fetch) { self.fetch = fetch }

  /// Store this entire rotating session as one Keychain item.
  public struct Session: Codable, Sendable {
    public let client: String
    public let access: String
    public let refresh: String
    public let expiry: Date
  }

  public struct Site: Decodable, Sendable {
    public let id: UInt64
    public let name: String?
    enum CodingKeys: String, CodingKey {
      case id = "energy_site_id"
      case name = "site_name"
    }
    public init(from decoder: Decoder) throws {
      let values = try decoder.container(keyedBy: CodingKeys.self)
      name = try values.decodeIfPresent(String.self, forKey: .name)
      if let number = try? values.decode(UInt64.self, forKey: .id) {
        id = number
      } else {
        id = try values.decodeIfPresent(String.self, forKey: .id).flatMap(UInt64.init) ?? 0
      }
    }
  }

  /// Register the app domain using a short-lived partner token, never a household token.
  public func register(client: String, secret: String, domain: String) async throws {
    let partner = try await token([
      "grant_type": "client_credentials", "client_id": client,
      "client_secret": secret, "audience": Self.region, "scope": "energy_device_data",
    ])
    var request = try authorized("/partner_accounts", access: partner.access)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(["domain": domain])
    _ = try await fetch(request)
  }

  public func authorization(client: String, state: String) throws -> URL {
    guard var url = URLComponents(string: "https://auth.tesla.com/oauth2/v3/authorize") else {
      throw ProviderError.invalidInput
    }
    url.queryItems = [
      "client_id": client, "response_type": "code", "redirect_uri": Self.redirect,
      "scope": Self.scope, "state": state, "prompt": "login",
    ].map { URLQueryItem(name: $0.key, value: $0.value) }
    guard let address = url.url else { throw ProviderError.invalidInput }
    return address
  }

  public func exchange(client: String, secret: String, code: String) async throws -> Session {
    try await token([
      "grant_type": "authorization_code", "client_id": client, "client_secret": secret,
      "code": code, "redirect_uri": Self.redirect, "audience": Self.region,
    ]).session(client)
  }

  /// Tesla rotates single-use refresh tokens. Persist the replacement before any site request.
  public func renew(_ session: Session) async throws -> Session {
    try await token([
      "grant_type": "refresh_token", "client_id": session.client, "refresh_token": session.refresh,
    ]).session(session.client)
  }

  public func sites(access: String) async throws -> [Site] {
    struct Products: Decodable { let response: [Site] }
    let data = try await fetch(authorized("/products", access: access))
    var seen = Set<UInt64>()
    return try JSONDecoder().decode(Products.self, from: data).response.filter {
      $0.id > 0 && seen.insert($0.id).inserted
    }
  }

  private func authorized(_ path: String, access: String) throws -> URLRequest {
    guard let url = URL(string: Self.region + "/api/1" + path), !access.isEmpty,
      !access.contains(where: \.isWhitespace)
    else { throw ProviderError.invalidInput }
    var request = URLRequest(url: url)
    request.setValue("Bearer " + access, forHTTPHeaderField: "Authorization")
    return request
  }

  private struct Token: Decodable {
    enum CodingKeys: String, CodingKey {
      case access = "access_token"
      case refresh = "refresh_token"
      case seconds = "expires_in"
    }
    let access: String
    let refresh: String?
    let seconds: Int?
    func session(_ client: String) throws -> Session {
      guard let refresh, !refresh.isEmpty, let seconds, seconds > 0, !access.isEmpty,
        !access.contains(where: \.isWhitespace)
      else { throw ProviderError.invalidPage }
      return Session(
        client: client, access: access, refresh: refresh,
        expiry: Date().addingTimeInterval(Double(seconds)))
    }
  }

  private func token(_ fields: [String: String]) async throws -> Token {
    guard let url = URL(string: "https://fleet-auth.prd.vn.cloud.tesla.com/oauth2/v3/token") else {
      throw ProviderError.invalidInput
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
    let body = try fields.map { key, value in
      guard
        let encoded = value.addingPercentEncoding(
          withAllowedCharacters: CharacterSet.alphanumerics.union(
            CharacterSet(charactersIn: "-._~")))
      else {
        throw ProviderError.invalidInput
      }
      return key + "=" + encoded
    }.joined(separator: "&")
    request.httpBody = Data(body.utf8)
    return try JSONDecoder().decode(Token.self, from: await fetch(request))
  }
}
