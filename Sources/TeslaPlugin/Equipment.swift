import Foundation

extension Tesla {
  /// Allowlist equipment labels. Never expose site names, identifiers or network addresses.
  public func equipment() async throws -> [String] {
    struct Response: Decodable {
      struct Site: Decodable {
        struct Component: Decodable {
          let partName: String?
          let model: String?
        }
        struct Components: Decodable {
          let batteries: [Component]?
          let gateways: [Component]?
          let wallConnectors: [Component]?
        }
        let components: Components?
        let installationDate: String?
      }
      let response: Site
    }
    let decoder = JSONDecoder()
    decoder.keyDecodingStrategy = .convertFromSnakeCase
    let bytes = try await siteRead("site_info", query: [])
    let info = try decoder.decode(Response.self, from: bytes).response
    var labels = [String]()
    for (category, items) in [
      ("Gateway", info.components?.gateways), ("Battery", info.components?.batteries),
      ("Charger", info.components?.wallConnectors),
    ] {
      for item in items ?? [] {
        let name = (item.partName ?? item.model ?? "Model unavailable").filter {
          $0.isLetter || $0.isNumber || " +.-()".contains($0)
        }
        labels.append(category + " · " + name.prefix(70))
      }
    }
    if let date = info.installationDate,
      date.prefix(10).wholeMatch(of: /[0-9]{4}-[0-9]{2}-[0-9]{2}/) != nil
    {
      labels.append("Installed · " + date.prefix(10))
    }
    return labels
  }
}
