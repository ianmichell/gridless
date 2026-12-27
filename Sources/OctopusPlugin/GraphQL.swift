import Foundation
import GridLessCore
import PluginAPI

/// Only decode structured status codes. Never log supplier messages or credential payloads.
private struct GraphResponse<Value: Decodable>: Decodable {
  struct Fault: Decodable {
    struct Details: Decodable { let errorCode: String? }
    let extensions: Details?
  }
  let errors: [Fault]?
  let data: Value?
}

private struct Session: Decodable {
  struct Credential: Decodable { let token: String }
  let obtainKrakenToken: Credential
}

extension Octopus {
  private static let login = """
    mutation Session($input: ObtainJSONWebTokenInput!) {
      obtainKrakenToken(input: $input) { token }
    }
    """

  func graphql<Value: Decodable>(
    _ query: String, variables: [String: Any] = [:],
    token: String? = nil
  ) async throws -> Value {
    guard let url = URL(string: "https://api.oegb-kraken.energy/v1/graphql/") else {
      throw ProviderError.invalidInput
    }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    if let token { request.setValue(token, forHTTPHeaderField: "Authorization") }
    request.httpBody = try JSONSerialization.data(withJSONObject: [
      "query": query, "variables": variables,
    ])
    let response = try tariffDecoder().decode(GraphResponse<Value>.self, from: await fetch(request))
    if let faults = response.errors, !faults.isEmpty {
      let codes = faults.compactMap(\.extensions?.errorCode)
      if codes.contains("KT-CT-1199") || codes.contains("KT-GB-4042") {
        throw ProviderError.http(429, retryAfter: nil)
      }
      if codes.contains("KT-CT-1135") { throw ProviderError.http(401, retryAfter: nil) }
      throw ProviderError.invalidPage
    }
    guard let value = response.data else { throw ProviderError.invalidPage }
    return value
  }

  /// The JWT lives only for this operation. Do not persist tokens or refresh credentials.
  func sessionToken() async throws -> String {
    let key = try await apiKey()
    guard Self.plausibleKey(key, mpan: mpan, serial: serial) else {
      throw ProviderError.invalidInput
    }
    let auth: Session = try await graphql(Self.login, variables: ["input": ["APIKey": key]])
    let token = auth.obtainKrakenToken.token
    guard !token.isEmpty, !token.contains(where: { $0.isWhitespace }) else {
      throw ProviderError.invalidPage
    }
    try Task.checkCancellation()
    return token
  }
}
