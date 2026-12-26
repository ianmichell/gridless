import Foundation
import GridLessCore
import OctopusPlugin
import PluginAPI
import Testing

/// Include a second property served by the same account to catch cross-property pairing.
private func fixture(ambiguous: Bool = false) throws -> Octopus {
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  return Octopus(
    point: point, mpan: "0000000000000", serial: "TEST", apiKey: { "fake" },
    fetch: { request in
      let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
      if body.contains("obtainKrakenToken") {
        return Data(#"{"data":{"obtainKrakenToken":{"token":"fixture"}}}"#.utf8)
      }
      #expect(request.value(forHTTPHeaderField: "Authorization") == "fixture")
      if body.contains("GridLessProperty") {
        let export =
          #"{"mpan":"1111111111111","direction":"EXPORT","meters":[{"serialNumber":"TEST"}]}"#
        return Data(
          """
          {"data":{"viewer":{"accounts":[{"number":"A-TEST","properties":[
          {"electricityMeterPoints":[{"mpan":"0000000000000","direction":"IMPORT","meters":[{"serialNumber":"TEST"}]},
          \(export)\(ambiguous ? ","+export:"")]},
          {"electricityMeterPoints":[{"mpan":"2222222222222","direction":"EXPORT","meters":[{"serialNumber":"TEST"}]}]}
          ]}]}}}
          """.utf8)
      }
      #expect(body.contains("A-TEST"))
      if body.contains("HeatPumpSnapshot") {
        return Data(
          #"{"data":{"devices":[{"deviceType":"HEAT_PUMPS","isSimulated":false,"status":{"targetTemperature":{"value":"18.5"}}}]}}"#
            .utf8)
      }
      #expect(body.contains("customerFlexibilityCampaignEvents"))
      return Data(
        """
        {"data":{"customerFlexibilityCampaignEvents":{"edges":[{"node":{"code":"demo",
        "startAt":"2026-02-01T17:00:00Z","endAt":"2026-02-01T17:30:00Z","isEventParticipant":null}}]}}}
        """.utf8)
    })
}

@Test func exportPairingRequiresOneActiveMatchAtTheImportProperty() async throws {
  #expect(try await fixture().pairedExport() == "1111111111111")
  await #expect(throws: ProviderError.invalidPage) {
    try await fixture(ambiguous: true).pairedExport()
  }
}

@Test func automaticAccountResolutionPreservesUnknownParticipationAndCredit() async throws {
  let plugin = try fixture()
  #expect(try await plugin.heatPumpStatus(account: "").first?.targetCelsius?.value == 18.5)
  let sessions = try await plugin.sessions(slug: "trial")
  let event = try #require(sessions.first)
  #expect(event.end.timeIntervalSince(event.start) == 1800)
  #expect(event.participating == nil)
  #expect(event.creditPence == nil)
  #expect(event.tokens == nil)
}

@Test(arguments: RateBand.allCases)
func publishedBandIsSelectedWithoutSendingAccountDetails(_ band: RateBand) async throws {
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let plugin = Octopus(
    point: point, mpan: "0000000000000", serial: "TEST",
    apiKey: { throw ProviderError.invalidInput },
    fetch: { request in
      #expect(request.url?.lastPathComponent == band.rawValue + "-unit-rates")
      #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
      return Data(
        #"{"next":null,"results":[{"valid_from":"2025-01-01T00:00:00Z","valid_to":null,"value_inc_vat":7.5}]}"#
          .utf8)
    })
  let start = try GridWeek.anchor("2025-01-02")
  let rates = try await plugin.rates(
    code: "E-1R-DEMO-A", window: start..<(start + 86400), band: band)
  #expect(rates.first?.pencePerKWh == 7.5)
}
