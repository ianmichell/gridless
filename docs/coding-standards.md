# Swift coding standards

Follow the [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/).
Use the toolchain's [swift-format](https://github.com/swiftlang/swift-format) for layout and lint.
The repository configuration captures its 6.4.4 defaults, including two spaces and a 100-column
target. Review formatter upgrades separately from functional changes.

## Design for the next reader

- Name APIs for clarity at the call site. Spell out domain terms and define unfamiliar abbreviations.
  Use CodingKeys for provider field names. Avoid raw numeric parameters with ambiguous units.
- Organise by responsibility within a SwiftPM target. Name files after their primary type or feature.
  Keep closely related private helpers nearby. Split files when unrelated behaviours change together.
- Default to immutable structs and enums. Choose a class for reference identity or lifecycle,
  an actor for shared mutable state and a protocol for a genuine boundary. Prefer composition.
  Keep symbols internal unless another module needs them.
- Use structured concurrency, Sendable values and cooperative cancellation. Avoid detached tasks,
  global mutable state and unchecked isolation. Inject time, networking and storage at boundaries.
- Validate external data at entry. Return actionable errors without sensitive payloads.
  Avoid forced unwraps, forced casts and silent failures. Document any unavoidable invariant.
- Write DocC summaries for public declarations. Document units, valid ranges, boundaries,
  side effects, thrown errors and cancellation where relevant. Explain formulas and link sources.

## Test observable behaviour

Use [Swift Testing](https://developer.apple.com/documentation/testing). Name tests for the behaviour
and expected result. Arrange inputs, exercise the public operation and assert observable outcomes.
Use #require for prerequisites and #expect for independent checks.

Ask which plausible defect would make the test fail. A pagination test must include a distinct
reading on page two. A rollback test must inspect persisted state after reopening. A daylight-saving
test for a daily query must exercise that query on 46- and 50-slot days.

- Compute expectations independently. Avoid duplicating implementation logic in assertions.
- Use deterministic clocks, synthetic payloads, fake transports and isolated temporary SQLite files.
  Never require live services, real credentials, wall-clock sleeps or test execution order.
- Cover invalid inputs, boundaries, cancellation and recovery as relevant. Include a regression
  test with a bug fix. Use coverage reports to locate untested paths. Passing counts alone cannot
  establish correctness.
