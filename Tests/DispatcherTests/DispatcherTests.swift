import Dispatcher
import Foundation
import GridLessCore
import GridLessStorage
import PluginAPI
import Testing

private actor Meter: PullPlugin, PollPlugin {
  let deviceID = UUID()
  static let discriminator = "org.example.meter"
  private var throttled: Bool
  private(set) var calls = 0
  init(throttled: Bool = false) { self.throttled = throttled }

  func poll() throws -> [Observation] {
    calls += 1
    if throttled {
      throttled = false
      throw ProviderError.http(429, retryAfter: "30")
    }
    return [
      try Observation(
        point: MeasurementPoint(device: Device(id: deviceID, category: "meter"), channel: "grid"),
        direction: .inbound, startUTC: 1, quantity: .power(watts: 25))
    ]
  }

  func pull(_ window: Range<Int64>) throws -> [Observation] {
    calls += 1
    return [
      try Observation(
        point: MeasurementPoint(device: Device(id: deviceID, category: "meter"), channel: "grid"),
        direction: .inbound, startUTC: window.lowerBound,
        quantity: .energy(wh: 25, seconds: Int64(window.count)), origin: .estimated)
    ]
  }
}

private struct Events: WatchPlugin {
  static let discriminator = "org.example.events"
  let opened: AsyncStream<Bool>.Continuation
  let closed: AsyncStream<Bool>.Continuation

  func watch() -> AsyncThrowingStream<Observation, Error> {
    AsyncThrowingStream { stream in
      stream.onTermination = { _ in closed.yield(true) }
      opened.yield(true)
    }
  }
}

private func withStore(_ test: (Store, Dispatcher) async throws -> Void) async throws {
  let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
  defer { try? FileManager.default.removeItem(at: file) }
  let store = try Store(at: file)
  let catalog = try PluginCatalog([Meter.self, Events.self])
  try await test(store, Dispatcher(catalog: catalog, sink: store))
}

@Test func throttlingDoesNotBlockAnotherConnectionOrCauseCatchUpBursts() async throws {
  try await withStore { store, dispatcher in
    let slow = Meter(throttled: true)
    let fast = Meter()
    let a = try await dispatcher.register(slow, id: UUID())
    let b = try await dispatcher.register(fast, id: UUID())
    let start = Date(timeIntervalSince1970: 100)
    for source in [a, b] { try await dispatcher.schedule(source, every: 10, starting: start) }
    #expect(await dispatcher.runDue(at: start) == [a])
    #expect(try await store.pendingReadings().map(\.source) == [b])
    _ = await dispatcher.runDue(at: start.addingTimeInterval(29))
    #expect(await slow.calls == 1)
    #expect(await fast.calls == 2)
    _ = await dispatcher.runDue(at: start.addingTimeInterval(30))
    #expect(try await Set(store.pendingReadings().map(\.source)) == [a, b])
    #expect(await slow.calls == 2)
  }
}

@Test func cursorResumesAndExplicitReplayIsIdempotent() async throws {
  try await withStore { store, dispatcher in
    let meter = Meter()
    let source = try await dispatcher.register(meter, id: UUID())
    try await dispatcher.pull(source, window: 0..<60)
    try await dispatcher.pull(source, window: 0..<120)
    try await dispatcher.pull(source, window: 0..<120)
    try await dispatcher.pull(source, window: 0..<60, resume: false)
    #expect(await meter.calls == 3)
    #expect(try await store.cursor(for: source) == 120)
    let rows = try await store.pendingReadings()
    #expect(rows.map(\.observation.startUTC) == [0, 60])
    #expect(rows.map(\.observation.origin) == [.estimated, .estimated])
    await #expect(throws: DispatchFailure.duplicate) {
      try await dispatcher.register(Meter(), id: source.id)
    }
  }
}

@Test(.timeLimit(.minutes(1))) func cancellingWatchClosesTransport() async throws {
  try await withStore { _, dispatcher in
    let opened = AsyncStream<Bool>.makeStream()
    let closed = AsyncStream<Bool>.makeStream()
    let plugin = Events(opened: opened.continuation, closed: closed.continuation)
    let source = try await dispatcher.register(plugin, id: UUID())
    let task = Task { try await dispatcher.watch(source) }
    var ready = opened.stream.makeAsyncIterator()
    #expect(await ready.next() == true)
    task.cancel()
    await #expect(throws: CancellationError.self) { try await task.value }
    var terminated = closed.stream.makeAsyncIterator()
    #expect(await terminated.next() == true)
  }
}

@Test(arguments: ["1800", "Thu, 01 Jan 1970 00:31:40 GMT"])
func manualThrottlingPersistsWithoutRetrying(_ hint: String) async throws {
  try await withStore { store, _ in
    let source = try Source("test", id: UUID())
    let now: @Sendable () -> Date = { Date(timeIntervalSince1970: 100) }
    let error = ProviderError.http(429, retryAfter: hint)
    await #expect(throws: error) {
      try await ManualRequest.run(for: source, budget: store, clock: now) { () -> Void in
        throw error
      }
    }
    #expect(try await store.nextAttempt(for: source) == 1900)
    await #expect(throws: ManualRequest.CoolingDown.self) {
      try await ManualRequest.run(
        for: source, budget: store, clock: { Date(timeIntervalSince1970: 1001) }
      ) {
        Issue.record("The server's deadline must override the local fifteen minutes")
      }
    }
  }
}

@Test func shortPacingAndUnspecifiedThrottleHaveSeparateDeadlines() async throws {
  try await withStore { store, _ in
    let source = try Source("example", id: UUID())
    func request(_ time: TimeInterval, throttle: Bool = false) async throws {
      try await ManualRequest.run(
        for: source, budget: store, cooldown: 5, clock: { Date(timeIntervalSince1970: time) }
      ) {
        if throttle { throw ProviderError.http(429, retryAfter: nil) }
      }
    }
    try await request(100)
    await #expect(throws: ManualRequest.CoolingDown.self) { try await request(104) }
    await #expect(throws: ProviderError.http(429, retryAfter: nil)) {
      try await request(105, throttle: true)
    }
    #expect(try await store.nextAttempt(for: source) == 1005)
    await #expect(throws: ManualRequest.CoolingDown.self) { try await request(110) }
    try await request(1005)
  }
}
@Test func weeklyBatchStopsAtAGapOrProviderError() async throws {
  var visited = [Int]()
  try await ManualRequest.weeklyBatch(
    count: 4, pause: {},
    page: { index in
      visited.append(index)
      return index == 0
    })
  #expect(visited == [0, 1])
  await #expect(throws: ProviderError.transport) {
    try await ManualRequest.weeklyBatch(
      count: 4, pause: {},
      page: { index in
        #expect(index == 0)
        throw ProviderError.transport
      })
  }
  await #expect(throws: ProviderError.invalidInput) {
    try await ManualRequest.weeklyBatch(count: 5) { _ in
      Issue.record("Oversized batch started")
      return true
    }
  }
}

@Test func dailyHistoryReplacesOnlyOnePollAndUsesLocalCalendarBoundaries() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
  let schedule = try CollectionSchedule(calendar: calendar, historyHour: 4)
  let clock = ISO8601DateFormatter()
  func date(_ stamp: String) throws -> Date { try #require(clock.date(from: stamp)) }
  let spring = try date("2024-04-01T03:00:00Z")
  let sunday = try date("2024-03-31T00:00:00Z")
  #expect(schedule.work(at: spring.addingTimeInterval(-1), lastChecked: nil) == .snapshot)
  #expect(schedule.work(at: spring, lastChecked: nil) == .history(endingOn: sunday))
  #expect(schedule.work(at: spring.addingTimeInterval(1800), lastChecked: sunday) == .snapshot)
  let autumn = try date("2024-10-28T04:00:00Z")
  let longDay = try date("2024-10-26T23:00:00Z")
  #expect(schedule.work(at: autumn, lastChecked: sunday) == .history(endingOn: longDay))
}

@Test func historyUsesShortSpacingAndStopsOnFailure() async throws {
  let dates = (0..<4).map { Date(timeIntervalSince1970: Double($0)) }
  var waits: [Int64] = []
  var reads: [Date] = []
  do {
    try await CollectionSchedule.drain(
      dates, pause: { waits.append($0) },
      read: { day in
        reads.append(day)
        if day == dates[2] { throw ProviderError.invalidPage }
      })
    Issue.record("Expected a provider error")
  } catch ProviderError.invalidPage {}
  #expect(reads == Array(dates.prefix(3)))
  #expect(waits == [30, 30])
}

@Test func historyWaitsForReservedSlotWithoutSpendingAnotherAttempt() async throws {
  try await withStore { store, _ in
    let source = try Source("example", id: UUID())
    let start: Int64 = 1_700_000_000
    _ = try await store.allowance(for: source, defaultLimit: 2, at: start)
    _ = try await store.reserveRequest(for: source, at: start, cooldown: 900)
    var instant = start + 400
    var delays: [Int64] = []
    var calls = 0
    try await CollectionSchedule.drain(
      [Date()], now: { instant },
      pause: { delay in
        delays.append(delay)
        instant += delay
      },
      read: { _ in
        let timestamp = Date(timeIntervalSince1970: Double(instant))
        try await ManualRequest.run(
          for: source, budget: store, cooldown: CollectionSchedule.historySpacing,
          clock: { timestamp }, operation: {})
        calls += 1
      })
    #expect(calls == 1)
    #expect(delays == [500])
    #expect(try await store.nextAttempt(for: source) == start + 930)
  }
}

@Test func installationQueuePreservesSpacingAcrossBatchesAndStopsAtFirstGap() async throws {
  let dates = (1...9).reversed().map { Date(timeIntervalSince1970: Double($0 * 86400)) }
  var reads: [Date] = []
  var waits: [Int64] = []
  do {
    try await CollectionSchedule.historyQueue(
      dates, pause: { waits.append($0) },
      read: { day in
        reads.append(day)
        if day == dates[5] { throw ProviderError.invalidPage }
      })
    Issue.record("Expected the first incomplete page to stop the queue")
  } catch ProviderError.invalidPage {}
  #expect(reads == Array(dates.prefix(6)))
  #expect(waits == [30, 30, 30, 30, 30])
  await #expect(throws: DispatchFailure.invalidSchedule) {
    try await CollectionSchedule.historyQueue([dates[0], dates[0]]) { _ in
      Issue.record("Duplicate dates must not reach the provider")
    }
  }
}

@Test func intradaySlotWaitsForDataAndRespectsThePriorRead() throws {
  var calendar = Calendar(identifier: .gregorian)
  calendar.timeZone = try #require(TimeZone(identifier: "Europe/London"))
  let start = try #require(ISO8601DateFormatter().date(from: "2026-06-01T23:00:00Z"))
  let schedule = try CollectionSchedule(calendar: calendar, historyHour: 4)
  #expect(!schedule.needsIntraday(at: start.addingTimeInterval(1799), lastRead: nil))
  #expect(schedule.needsIntraday(at: start.addingTimeInterval(1800), lastRead: nil))
  #expect(!schedule.needsIntraday(at: start.addingTimeInterval(7199), lastRead: start))
  #expect(schedule.needsIntraday(at: start.addingTimeInterval(7200), lastRead: start))
}
