import Foundation
import GridLessCore

/// One independently configured connection. The host owns its persistent UUID.
public protocol Plugin: Sendable {
  static var discriminator: String { get }
}

/// Fetch a bounded, half-open window of UTC Unix seconds.
public protocol PullPlugin: Plugin {
  func pull(_ window: Range<Int64>) async throws -> [Observation]
}

/// Perform exactly one current-state read.
public protocol PollPlugin: Plugin {
  func poll() async throws -> [Observation]
}

/// Release transport resources on stream termination or cancellation.
public protocol WatchPlugin: Plugin {
  func watch() async throws -> AsyncThrowingStream<Observation, Error>
}

/// Safe errors for the scheduler. Never include URLs or response bodies.
public enum ProviderError: Error, Equatable {
  case invalidInput, transport
  case http(Int, retryAfter: String?)
  case invalidPage
}

/// Optional account metadata and published unit rates. Each call performs one bounded read.
public protocol TariffPlugin: Plugin {
  func agreements(account: String) async throws -> TariffHistory
  func rates(code: String, window: Range<Int64>) async throws -> [TariffPeriod]
}

/// Optional authenticated discovery without a manually entered account number.
public protocol AgreementDiscoveryPlugin: Plugin {
  func discoverAgreements() async throws -> TariffHistory
}

/// Optional read-only inspection of current heating state.
public protocol HeatPumpStatusPlugin: Plugin {
  func heatPumpStatus(account: String) async throws -> [HeatPumpSnapshot]
}
