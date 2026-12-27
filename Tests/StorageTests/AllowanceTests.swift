import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage
import Testing

@Test func sharedAllowanceSurvivesRestartAndDoesNotChargeBlockedReads() async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let first = try Store(at: file)
  let a = try Source("test", id: UUID())
  let b = try Source("test", id: UUID())
  let other = try Source("other", id: UUID())
  let start = try GridWeek.anchor("2025-01-01")
  let next = try GridWeek.anchor("2025-02-01")
  let initial = try await first.allowance(for: a, defaultLimit: 1, at: start)
  #expect(initial.remaining == 1)
  #expect(try await first.reserveRequest(for: a, at: start, cooldown: 10))
  #expect(try await !first.reserveRequest(for: a, at: start + 1, cooldown: 10))
  let second = try Store(at: file)
  let limit = try await second.allowance(for: b, defaultLimit: 99, at: start + 2)
  #expect(limit.maximum == 1)
  #expect(limit.used == 1)
  await #expect(throws: MonthlyAllowance.Exhausted.self) {
    try await second.reserveRequest(for: b, at: start + 3, cooldown: 10)
  }
  #expect(try await second.nextAttempt(for: b) == nil)
  #expect(try await second.reserveRequest(for: other, at: start + 3, cooldown: 10))
  let changed = try await second.allowance(for: b, defaultLimit: 1, setting: 2, at: start + 4)
  #expect(changed.remaining == 1)
  #expect(try await first.reserveRequest(for: b, at: start + 4, cooldown: 10))
  #expect(try await first.reserveRequest(for: b, at: next, cooldown: 10))
  let renewed = try await second.allowance(for: a, defaultLimit: 1, at: next)
  #expect(renewed.remaining == 1)
  let disabled = try await second.allowance(for: a, defaultLimit: 1, setting: 0, at: next)
  #expect(disabled.remaining == 0)
  await #expect(throws: MonthlyAllowance.Exhausted.self) {
    try await first.reserveRequest(for: a, at: next, cooldown: 10)
  }
}
