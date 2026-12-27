import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage
import OctopusPlugin
import PluginAPI
import Testing

@Test func independentBackfillFetchesEarlierExportBehindSampleCursor() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let store = try Store(at: file)
  let dispatcher = try Dispatcher(catalog: PluginCatalog([Octopus.self]), sink: store)
  let meter = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let plugin = Octopus(
    point: meter, direction: .outbound, scope: .week, mpan: "0000000000000",
    serial: "TEST", apiKey: { "fake" },
    fetch: { request in
      let url = try #require(request.url)
      let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      #expect(items.contains(URLQueryItem(name: "page_size", value: "340")))
      #expect(items.contains(URLQueryItem(name: "period_to", value: "1970-01-07T00:00:00Z")))
      return Data(
        """
        {"next":null,"results":[{"interval_start":"1970-01-01T00:00:00Z",
        "interval_end":"1970-01-01T00:30:00Z","consumption":0.047}]}
        """.utf8)
    })
  let source = try await dispatcher.register(plugin, id: UUID())
  try await store.commit([], checkpoint: Checkpoint(source: source, through: 604800))
  try await dispatcher.pull(source, window: 0..<518400, resume: false)
  let rows = try await store.measurements()
  #expect(rows.map(\.observation.direction) == [.outbound])
  #expect(rows.map(\.observation.quantity.value) == [47])
  #expect(try await store.cursor(for: source) == 604800)
  await #expect(throws: ProviderError.invalidInput) { try await plugin.pull(0..<610200) }
}

@Test func accountSelectionKeepsOnlyChosenAgreementAndVerifiesExport() async throws {
  let meter = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let plugin = Octopus(
    point: meter, mpan: "0000000000000", serial: "TEST", apiKey: { "fake" },
    fetch: { request in
      #expect(request.url?.path == "/v1/accounts/A-TEST")
      #expect(request.value(forHTTPHeaderField: "Authorization") == "Basic ZmFrZTo=")
      return Data(
        """
        {"properties":[{"electricity_meter_points":[
          {"mpan":"0000000000001","is_export":false,"meters":[{"serial_number":"TEST"}],"agreements":[]},
          {"mpan":"0000000000000","is_export":true,"meters":[{"serial_number":"TEST"}],
           "agreements":[{"tariff_code":"E-1R-DEMO-A","valid_from":"1970-01-01T01:00:00+01:00","valid_to":null}]}
        ]}]}
        """.utf8)
    })
  let result = try await plugin.agreements(account: "A-TEST")
  #expect(result.direction == .outbound)
  #expect(result.agreements.map(\.code) == ["E-1R-DEMO-A"])
  #expect(result.agreements.first?.covers(0..<86400) == true)
}

@Test func publishedPricesNeverSendCredentialsAndPreserveDecimalPence() async throws {
  let meter = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let plugin = Octopus(
    point: meter, mpan: "0000000000000", serial: "TEST",
    apiKey: { throw ProviderError.invalidInput },
    fetch: { request in
      #expect(
        request.url?.path
          == "/v1/products/DEMO-01/electricity-tariffs/E-1R-DEMO-01-A/standard-unit-rates")
      #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
      return Data(
        """
        {"next":null,"results":[{"valid_from":"1970-01-01T00:00:00Z",
         "valid_to":"1970-01-02T00:00:00Z","value_exc_vat":6.7842,"value_inc_vat":7.1234}]}
        """.utf8)
    })
  let prices = try await plugin.rates(code: "E-1R-DEMO-01-A", window: 0..<86400)
  #expect(prices.first?.pencePerKWh == Decimal(string: "7.1234"))
  #expect(prices.first?.excludingVATPencePerKWh == Decimal(string: "6.7842"))
  #expect(prices.first?.vatPencePerKWh == Decimal(string: "0.3392"))
}

@Test func emptyPriceSeriesIsDifferentFromZeroPenceOrAnIncompletePage() async throws {
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  func plugin(next: String) -> Octopus {
    Octopus(
      point: point, mpan: "0000000000000", serial: "TEST",
      apiKey: { throw ProviderError.invalidInput },
      fetch: { _ in Data("{\"next\":\(next),\"results\":[]}".utf8) })
  }
  let rates = try await plugin(next: "null").rates(code: "E-1R-DEMO-A", window: 0..<86400)
  #expect(rates.isEmpty)
  await #expect(throws: ProviderError.invalidPage) {
    try await plugin(next: "\"page2\"").rates(code: "E-1R-DEMO-A", window: 0..<86400)
  }
}
