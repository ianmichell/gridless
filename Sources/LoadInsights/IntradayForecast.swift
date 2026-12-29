import Foundation
import PluginAPI

/// Estimate remaining kWh using paired readings from the same local cutoff.
package struct IntradayForecast: Sendable, Plugin {
  package static let discriminator = "remaining-load-v1"

  package struct Example: Sendable {
    package let used: Double
    package let remaining: Double

    package init(used: Double, remaining: Double) {
      self.used = used
      self.remaining = remaining
    }
  }

  package let observed: Double
  package let usual: Double
  package let total: Double
  package let error: Double
  package let baselineError: Double
  package let range: ClosedRange<Double>

  /// Fit a line to the prior 28 days. Without variation the intercept alone is sufficient.
  private static func estimate(_ rows: ArraySlice<Example>, used: Double) -> Double {
    let count = Double(rows.count)
    let x = rows.reduce(0) { $0 + $1.used } / count
    let y = rows.reduce(0) { $0 + $1.remaining } / count
    let variance = rows.reduce(0) { $0 + ($1.used - x) * ($1.used - x) }
    let covariance = rows.reduce(0) { $0 + ($1.used - x) * ($1.remaining - y) }
    let slope = variance > 1e-8 ? covariance / variance : 0
    return max(0, y + slope * (used - x))
  }

  /// Compare with carrying forward the median remainder. Replay errors describe
  /// historical uncertainty at this cutoff, without assuming a normal distribution.
  package init?(examples: [Example], observed: Double) {
    let days = Array(examples.suffix(56))
    guard days.count == 56, observed.isFinite, observed >= 0,
      days.allSatisfy({
        $0.used.isFinite && $0.remaining.isFinite && $0.used >= 0 && $0.remaining >= 0
      })
    else { return nil }
    func median(_ values: [Double]) -> Double {
      let sorted = values.sorted()
      return (sorted[13] + sorted[14]) / 2
    }
    var residuals = [Double]()
    var baseline = [Double]()
    for i in 28..<56 {
      let prior = days[(i - 28)..<i]
      residuals.append(days[i].remaining - Self.estimate(prior, used: days[i].used))
      baseline.append(days[i].remaining - median(prior.map(\.remaining)))
    }
    let recent = days.suffix(28)
    self.observed = observed
    usual = median(recent.map(\.used))
    error = residuals.map(abs).reduce(0, +) / 28
    baselineError = baseline.map(abs).reduce(0, +) / 28
    let regression = error < baselineError
    total =
      observed
      + (regression ? Self.estimate(recent, used: observed) : median(recent.map(\.remaining)))
    let spread = (regression ? residuals : baseline).map(abs).sorted()[22]
    range = max(observed, total - spread)...(total + spread)
  }
}
