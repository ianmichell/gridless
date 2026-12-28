import GridLessCore
import GridLessStorage

/// Check the current projection before reserving a site read. Optional channels vary by site.
enum SiteCoverage {
  static func complete(_ day: Range<Int64>, source: Source, store: Store) async throws -> Bool {
    let rows = try await store.measurements(in: day)
    return covers(day, rows: rows, source: source)
  }

  static func nextGap(in week: GridWeek, source: Source, store: Store) async throws -> Range<Int64>?
  {
    for day in week.days.reversed() {
      try Task.checkCancellation()
      if try await !complete(day, source: source, store: store) { return day }
    }
    return nil
  }

  static func covers(_ day: Range<Int64>, rows: [Reading], source: Source) -> Bool {
    let energy = rows.filter {
      let item = $0.observation
      return $0.source == source && item.point.device.id == source.id
        && item.origin == .measured && item.quantity.metric == .electricalEnergy
        && item.quantity.kind == .intervalTotal && item.quantity.seconds == 300
    }
    guard !energy.isEmpty else { return false }
    let slots = Set(stride(from: day.lowerBound, to: day.upperBound, by: 300))
    return Dictionary(grouping: energy, by: \.streamID).values.allSatisfy { series in
      series.count == slots.count && Set(series.map { $0.observation.startUTC }) == slots
    }
  }
}
