import Foundation
import GridLessCore
import OctopusPlugin
import PluginAPI
import Testing

@Test func discoveryExchangesKeyAndDiscardsUnrelatedAgreements() async throws {
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let plugin = Octopus(
    point: point, mpan: "0000000000000", serial: "FAKE", apiKey: { "synthetic" },
    fetch: { request in
      #expect(request.httpMethod == "POST")
      #expect(request.url?.absoluteString == "https://api.oegb-kraken.energy/v1/graphql/")
      let body = try #require(request.httpBody)
      let json = try #require(JSONSerialization.jsonObject(with: body) as? [String: Any])
      let query = try #require(json["query"] as? String)
      if query.contains("obtainKrakenToken") {
        let vars = try #require(json["variables"] as? [String: [String: String]])
        #expect(vars["input"]?["APIKey"] == "synthetic")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        return Data(#"{"data":{"obtainKrakenToken":{"token":"short-lived"}}}"#.utf8)
      }
      #expect(query.hasPrefix("query "))
      #expect(request.value(forHTTPHeaderField: "Authorization") == "short-lived")
      #expect(!String(decoding: body, as: UTF8.self).contains("synthetic"))
      return Data(
        """
        {"data":{"viewer":{"accounts":[{"properties":[{"electricityMeterPoints":[
          {"mpan":"1111111111111","direction":"EXPORT","meters":[{"serialNumber":"FAKE"}]},
          {"mpan":"0000000000000","direction":"IMPORT","meters":[{"serialNumber":"FAKE"}],
           "agreements":[{"isRevoked":true},{"isRevoked":false,"validFrom":"2025-02-01T00:00:00Z",
           "validTo":null,"tariff":{"tariffCode":"E-1R-DEMO-A"}}]}
        ]}]}]}}}
        """.utf8)
    })
  let history = try await plugin.discoverAgreements()
  #expect(history.direction == .inbound)
  #expect(history.agreements.map(\.code) == ["E-1R-DEMO-A"])
  let encoded = String(decoding: try JSONEncoder().encode(history), as: UTF8.self)
  for forbidden in ["0000000000000", "FAKE", "synthetic", "short-lived"] {
    #expect(!encoded.contains(forbidden))
  }
}

@Test func graphqlRateLimitRejectsPartialResultWithoutFetchingAgain() async throws {
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let plugin = Octopus(
    point: point, mpan: "0000000000000", serial: "FAKE", apiKey: { "synthetic" },
    fetch: { request in
      #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
      return Data(
        """
        {"data":{"obtainKrakenToken":{"token":"unused"}},
         "errors":[{"extensions":{"errorCode":"KT-CT-1199"}}]}
        """.utf8)
    })
  await #expect(throws: ProviderError.http(429, retryAfter: nil)) {
    try await plugin.discoverAgreements()
  }
}

@Test func heatPumpSnapshotKeepsSourceTimestampsAndSkipsSimulatedDevices() async throws {
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let plugin = Octopus(
    point: point, mpan: "0000000000000", serial: "FAKE", apiKey: { "synthetic" },
    fetch: { request in
      if request.value(forHTTPHeaderField: "Authorization") == nil {
        return Data(#"{"data":{"obtainKrakenToken":{"token":"test"}}}"#.utf8)
      }
      let body = try #require(request.httpBody)
      #expect(String(decoding: body, as: UTF8.self).contains("SmartFlexHeatPumpStatus"))
      return Data(
        """
        {"data":{"devices":[{"deviceType":"ELECTRIC_VEHICLES"},
          {"deviceType":"HEAT_PUMPS","isSimulated":true,"status":{}},
          {"deviceType":"HEAT_PUMPS","isSimulated":false,"name":"Synthetic heating","status":{
            "currentTemperatures":[{"value":"19.25","timestamp":"1970-01-01T00:00:03Z","zone":"test"},null],
            "targetTemperature":{"value":20,"timestamp":"1970-01-01T00:00:01Z"},
            "mode":{"value":"HEATING","timestamp":null},"activity":null
          }}]}}
        """.utf8)
    })
  let result = try await plugin.heatPumpStatus(account: "A-TEST")
  #expect(result.count == 1)
  let first = try #require(result.first)
  #expect(first.name == "Synthetic heating")
  #expect(first.zones.first?.name == "test")
  #expect(first.mode?.value == "HEATING")
  #expect(first.activity == nil)
  #expect(first.zones.first?.celsius.value == 19.25)
  #expect(first.zones.first?.celsius.timestamp?.timeIntervalSince1970 == 3)
  #expect(first.targetCelsius?.value == 20)
  #expect(first.targetCelsius?.timestamp?.timeIntervalSince1970 == 1)
}
