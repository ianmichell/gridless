import Foundation
import GridLessCore
import PluginAPI

extension Octopus {
  /// One bounded page. The campaign identifier comes from the supplier, never guessed.
  public func sessions(slug: String) async throws -> [FlexEvent] {
    struct Result: Decodable {
      struct Page: Decodable {
        struct Edge: Decodable {
          struct Event: Decodable {
            let code: String
            let startAt: Date
            let endAt: Date
            let isEventParticipant: Bool?
          }
          let node: Event
        }
        let edges: [Edge]
      }
      let customerFlexibilityCampaignEvents: Page
    }
    guard (1...64).contains(slug.count),
      slug.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) })
    else { throw ProviderError.invalidInput }
    let token = try await sessionToken()
    let number = try await resolvedAccount("", token: token)
    let data: Result = try await graphql(
      """
      query Campaign($account:String!,$point:String!,$slug:String!) {
        customerFlexibilityCampaignEvents(accountNumber:$account,supplyPointIdentifier:$point,campaignSlug:$slug,first:20) {
          edges { node { code startAt endAt isEventParticipant } }
        }
      }
      """, variables: ["account": number, "point": mpan, "slug": slug], token: token)
    return try data.customerFlexibilityCampaignEvents.edges.map { edge in
      let event = edge.node
      return try FlexEvent(
        code: slug + "." + event.code, kind: .other, start: event.startAt, end: event.endAt,
        participating: event.isEventParticipant)
    }
  }
}
