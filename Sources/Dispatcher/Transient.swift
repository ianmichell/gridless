import Foundation
import GridLessCore
import PluginAPI

extension Dispatcher {
  /// Serial, in-memory samples only. No catch-up after sleep, retries or ledger commits.
  public func transient<P: Plugin, Value: Sendable>(
    _ source: Source, using type: P.Type,
    readSample: @Sendable (P) async throws -> Value,
    receive: @Sendable (Value) async -> Void
  ) async throws {
    while !Task.isCancelled {
      let value = try await read(source, using: type, operation: readSample)
      try Task.checkCancellation()
      await receive(value)
      try await Task.sleep(for: .seconds(10))
    }
  }
}
