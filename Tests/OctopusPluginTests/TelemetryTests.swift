import Foundation
import GridLessCore
import OctopusPlugin
import PluginAPI
import Testing

@Test func liveDemandKeepsSignAndIsNeverAnEnergyTotal() async throws {
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let plugin = Octopus(
    point: point, mpan: "0000000000000", serial: "FAKE", apiKey: { "fixture" },
    fetch: { request in
      let body = String(decoding: try #require(request.httpBody), as: UTF8.self)
      if body.contains("obtainKrakenToken") {
        return Data(#"{"data":{"obtainKrakenToken":{"token":"fixture"}}}"#.utf8)
      }
      if body.contains("GridLessProperty") {
        #expect(body.contains("smartImportElectricityMeter"))
        return Data(
          """
          {"data":{"viewer":{"accounts":[{"number":"A-TEST","properties":[{"electricityMeterPoints":[
          {"mpan":"0000000000000","direction":"IMPORT","meters":[{"serialNumber":"FAKE","smartImportElectricityMeter":{"deviceId":"test-device"}}]}
          ]}]}]}}}
          """.utf8)
      }
      #expect(body.contains("test-device"))
      #expect(!body.contains("0000000000000"))
      return Data(
        """
        {"data":{"smartMeterTelemetry":[{"readAt":"2025-04-01T12:00:00Z","demand":"-250.5"},{"readAt":"2025-04-01T11:59:50Z","demand":320}]}}
        """.utf8)
    })
  let result = try await plugin.poll()
  let reading = try #require(result.first)
  #expect(reading.direction == .net)
  #expect(reading.quantity.value == -250.5)
  #expect(reading.quantity.kind == .instantaneous)
  #expect(reading.quantity.metric == .activePower)
}
