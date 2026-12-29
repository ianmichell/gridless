import Foundation
import PluginAPI

private enum LastWeek: DailyLoadModel {
  static let discriminator = "weekly-lag-v1"
  static func predict(history: [Double]) -> Double { history[history.count - 7] }
}

private enum WeekdayMedian: DailyLoadModel {
  static let discriminator = "weekday-median-v1"
  static func predict(history: [Double]) -> Double {
    let peers = stride(from: 7, through: 56, by: 7).map { history[history.count - $0] }.sorted()
    return (peers[3] + peers[4]) / 2
  }
}

/// Ordinary least squares on yesterday and the previous week's matching day.
/// Centring avoids fitting a separate intercept. Fall back on singular histories.
private enum LagRegression: DailyLoadModel {
  static let discriminator = "lag-regression-v1"
  static func predict(history: [Double]) -> Double {
    let n = history.count
    let count = Double(n - 7)
    let x = history[6..<(n - 1)].reduce(0, +) / count
    let y = history[..<(n - 7)].reduce(0, +) / count
    let z = history[7...].reduce(0, +) / count
    var xx = 0.0
    var yy = 0.0
    var xy = 0.0
    var xz = 0.0
    var yz = 0.0
    for i in 7..<n {
      let a = history[i - 1] - x
      let b = history[i - 7] - y
      let c = history[i] - z
      xx += a * a
      yy += b * b
      xy += a * b
      xz += a * c
      yz += b * c
    }
    let det = xx * yy - xy * xy
    guard det > 1e-10 * xx * yy else { return LastWeek.predict(history: history) }
    let recent = (xz * yy - yz * xy) / det
    let weekly = (yz * xx - xz * xy) / det
    return max(0, z + recent * (history[n - 1] - x) + weekly * (history[n - 7] - y))
  }
}

/// Retrospective comparison on revised measurements. No claim about data arrival time.
package struct Comparison: Sendable {
  package struct Score: Sendable {
    package let model: String
    package let meanAbsoluteError: Double
    package let lastPrediction: Double
  }
  package let scores: [Score]
  package let actual: Double
  package let recent: [Double]
  package let previous: [Double]
  package var recentMean: Double { recent.reduce(0, +) / Double(recent.count) }
  package var previousMean: Double { previous.reduce(0, +) / Double(previous.count) }
  package var percentChange: Double? {
    guard previousMean > 0 else { return nil }
    return (recentMean - previousMean) / previousMean * 100
  }
  package static let days = 84

  /// Refit on eight weeks before each of 28 held-out days. Never bridge a gap.
  package init?(dailyKWh: [Double?]) {
    let values = dailyKWh.suffix(Self.days).compactMap { $0 }
    guard values.count == Self.days, values.allSatisfy({ $0.isFinite && $0 >= 0 }),
      let last = values.last
    else { return nil }
    actual = last
    recent = Array(values.suffix(28))
    previous = Array(values.dropLast(28).suffix(28))
    let models: [any DailyLoadModel.Type] = [LastWeek.self, WeekdayMedian.self, LagRegression.self]
    scores = models.map { model in
      var error = 0.0
      var prediction = 0.0
      for day in 56..<Self.days {
        prediction = model.predict(history: Array(values[(day - 56)..<day]))
        error += abs(values[day] - prediction)
      }
      return Score(
        model: model.discriminator, meanAbsoluteError: error / 28, lastPrediction: prediction)
    }
  }
}
