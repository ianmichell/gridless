import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage
import OctopusPlugin
import PluginAPI
import Testing

private actor Requests {
  private(set) var count = 0
  func received() { count += 1 }
}

@Test func oneDayReplaysOfflineAndPreservesGaps() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let store = try Store(at: file)
  let catalog = try PluginCatalog([Octopus.self])
  let dispatcher = try Dispatcher(catalog: catalog, sink: store)
  let calls = Requests()
  let meter = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let plugin = Octopus(
    point: meter, mpan: "0000000000000", serial: "TEST", apiKey: { "fake" },
    fetch: { request in
      await calls.received()
      let url = try #require(request.url)
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      #expect(query.contains(URLQueryItem(name: "period_to", value: "1970-01-02T00:00:00Z")))
      #expect(request.value(forHTTPHeaderField: "Authorization") == "Basic ZmFrZTo=")
      return Data(
        """
        {"next":null,"results":[{"interval_start":"1970-01-01T00:00:00Z",
        "interval_end":"1970-01-01T00:30:00Z","consumption":0.725}]}
        """.utf8)
    })
  let source = try await dispatcher.register(plugin, id: UUID())
  try await dispatcher.pull(source, window: 0..<86400)
  try await dispatcher.pull(source, window: 0..<86400)
  #expect(await calls.count == 1)
  #expect(try await store.cursor(for: source) == 86400)
  #expect(try await store.measurements().map(\.observation.quantity.value) == [725])
}

@Test(arguments: [401, 429, 200, 500])
func failedSamplesNeverRetryOrCommitPartialResults(_ status: Int) async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let store = try Store(at: file)
  let dispatcher = try Dispatcher(catalog: PluginCatalog([Octopus.self]), sink: store)
  let calls = Requests()
  let meter = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let plugin = Octopus(
    point: meter, mpan: "0000000000000", serial: "TEST", apiKey: { "fake" },
    fetch: { request in
      await calls.received()
      if status != 200 { throw ProviderError.http(status, retryAfter: "60") }
      let path = try #require(request.url?.path)
      return Data(
        """
        {"next":"https://api.oegb-kraken.energy\(path)?page=2","results":[]}
        """.utf8)
    })
  let source = try await dispatcher.register(plugin, id: UUID())
  await #expect(throws: ProviderError.invalidInput) {
    try await dispatcher.pull(source, window: 0..<88200)
  }
  #expect(await calls.count == 0)
  let expected = status == 200 ? ProviderError.invalidPage : .http(status, retryAfter: "60")
  await #expect(throws: expected) { try await dispatcher.pull(source, window: 0..<86400) }
  #expect(await calls.count == 1)
  #expect(try await store.cursor(for: source) == nil)
  #expect(try await store.events().isEmpty)
}

@Test func malformedIntervalIsRejected() async throws {
  let point = try MeasurementPoint(device: Device(id: UUID(), category: "meter"), channel: "grid")
  let plugin = Octopus(
    point: point, mpan: "0000000000000", serial: "TEST", apiKey: { "fake" },
    fetch: { _ in
      Data(
        """
        {"next":null,"results":[{"interval_start":"1970-01-01T00:00:00Z",
        "interval_end":"1970-01-01T00:15:00Z","consumption":0.2}]}
        """.utf8)
    })
  await #expect(throws: ProviderError.invalidPage) { try await plugin.pull(0..<86400) }
}
