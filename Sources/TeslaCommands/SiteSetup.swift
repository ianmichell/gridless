import CommandAPI
import Foundation
import GridLessCredentials
import PluginAPI
import TeslaPlugin

extension TeslaCommands {
  /// First-run partner registration is separate from household authorisation.
  static func connect(file: URL, saved: Connection?) async throws {
    let client = try Terminal.prompt("Tesla Client ID (hidden): ")
    let secret = try Terminal.prompt("Tesla Client Secret (hidden): ")
    guard !client.contains(where: \.isWhitespace), !secret.contains(where: \.isWhitespace) else {
      throw ProviderError.invalidInput
    }
    let service = FleetLogin()
    if saved?.oauth != true {
      print("Registering the GridLess domain with Tesla EU…")
      try await service.register(client: client, secret: secret, domain: "gridless.oneka.co.uk")
    }
    print("Sign in to Tesla in your browser. Allow Energy Product Information.")
    let code = try await LocalCallback.login(service, client: client)
    let session = try await service.exchange(client: client, secret: secret, code: code)
    let sites = try await service.sites(access: session.access)
    let id = try selectSite(sites, existing: saved?.site)
    let config = Connection(id: saved?.id ?? UUID(), site: id, oauth: true)
    try await store(session, in: Keychain(source: config.source))
    try PropertyListEncoder().encode(config).write(to: file, options: .atomic)
    print("Energy site connected. Run gridless tesla sample live to save a snapshot.")
  }

  static func selectSite(_ sites: [FleetLogin.Site], existing: UInt64?) throws -> UInt64 {
    if let existing {
      guard sites.contains(where: { $0.id == existing }) else {
        throw LoginFailure("The saved site is unavailable. Check the Tesla account.")
      }
      return existing
    }
    guard let first = sites.first else {
      throw LoginFailure("No energy sites found. Check account access and permissions.")
    }
    if sites.count == 1 { return first.id }
    for (index, site) in sites.enumerated() {
      let name = (site.name ?? "Energy site").filter {
        !$0.isNewline
          && $0.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
      }
      print("\(index+1). \(name) (…\(String(site.id).suffix(4)))")
    }
    guard let number = Int(try Terminal.prompt("Choose site number (hidden): ")),
      (1...sites.count).contains(number)
    else { throw ProviderError.invalidInput }
    return sites[number - 1].id
  }

  private static func store(_ session: FleetLogin.Session, in keychain: Keychain) async throws {
    try await keychain.save(JSONEncoder().encode(session).base64EncodedString())
  }

  /// Legacy manually entered tokens continue to work until the user reconnects.
  static func accessToken(_ keychain: Keychain, oauth: Bool) async throws -> String {
    let raw = try await keychain.read()
    guard oauth else { return raw }
    guard let data = Data(base64Encoded: raw) else { throw CredentialError.invalid }
    let session = try JSONDecoder().decode(FleetLogin.Session.self, from: data)
    if session.expiry.timeIntervalSinceNow > 120 { return session.access }
    let next = try await FleetLogin().renew(session)
    try await store(next, in: keychain)
    return next.access
  }
}
