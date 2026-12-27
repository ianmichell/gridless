import Foundation
import TeslaPlugin
import Testing

@Test func signInRequestsOnlyEnergyAndSessionScopes() throws {
  let url = try FleetLogin().authorization(client: "example", state: "nonce")
  #expect(url.host == "auth.tesla.com")
  let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
  #expect(fields.first { $0.name == "redirect_uri" }?.value == "http://localhost:8765/callback")
  #expect(fields.first { $0.name == "scope" }?.value == "openid offline_access energy_device_data")
  #expect(fields.first { $0.name == "state" }?.value == "nonce")
}

@Test func discoverySkipsCarsAndDeduplicatesSites() async throws {
  let service = FleetLogin { request in
    #expect(request.url?.path == "/api/1/products")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer user")
    return Data(
      #"{"response":[{"vin":"example"},{"energy_site_id":"42"},{"energy_site_id":42},{"energy_site_id":55}]}"#
        .utf8)
  }
  let sites = try await service.sites(access: "user")
  #expect(sites.map(\.id) == [42, 55])
}

@Test func loginEncodesSecretAndRotatesRefreshToken() async throws {
  let service = FleetLogin { request in
    #expect(request.url?.host == "fleet-auth.prd.vn.cloud.tesla.com")
    #expect(request.httpMethod == "POST")
    let body = String(decoding: request.httpBody ?? Data(), as: UTF8.self)
    if body.contains("grant_type=refresh_token") {
      #expect(body.contains("refresh_token=original"))
      #expect(!body.contains("client_secret"))
      return Data(#"{"access_token":"next","refresh_token":"replacement","expires_in":3600}"#.utf8)
    }
    #expect(body.contains("client_secret=a%2Bb%26c"))
    #expect(body.contains("grant_type=authorization_code"))
    return Data(#"{"access_token":"first","refresh_token":"original","expires_in":3600}"#.utf8)
  }
  let session = try await service.exchange(client: "example", secret: "a+b&c", code: "fixture")
  let next = try await service.renew(session)
  #expect(next.access == "next")
  #expect(next.refresh == "replacement")
}

@Test func registrationUsesPartnerTokenOnly() async throws {
  let service = FleetLogin { request in
    if request.url?.host == "fleet-auth.prd.vn.cloud.tesla.com" {
      #expect(
        String(decoding: request.httpBody ?? Data(), as: UTF8.self).contains(
          "grant_type=client_credentials"))
      return Data(#"{"access_token":"partner"}"#.utf8)
    }
    #expect(request.url?.path == "/api/1/partner_accounts")
    #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer partner")
    try #expect(
      JSONDecoder().decode([String: String].self, from: request.httpBody ?? Data()) == [
        "domain": "example.org"
      ])
    return Data("{}".utf8)
  }
  try await service.register(client: "example", secret: "fixture", domain: "example.org")
}
