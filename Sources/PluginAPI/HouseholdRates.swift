import Foundation
import GridLessCore

/// Optional provider rules for which household prices can apply at an instant.
/// Nil leaves the plan unresolved. The host still checks agreement and price coverage.
package protocol HouseholdRates: Plugin {
  static func possibleBands(code: String, at date: Date) -> Set<RateBand>?
}
