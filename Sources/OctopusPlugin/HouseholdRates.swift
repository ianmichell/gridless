import Foundation
import GridLessCore
import PluginAPI

extension Octopus: HouseholdRates {
  /// Intelligent Octopus Go guarantees household off-peak from 23:30 to 05:30.
  /// Additional smart slots require dispatch evidence. Never substitute vehicle prices.
  package static func possibleBands(code: String, at date: Date) -> Set<RateBand>? {
    guard code.hasPrefix("E-1R-IOG-SMB-") || code.hasPrefix("E-2R-IOG-SMB-"),
      let zone = TimeZone(identifier: "Europe/London")
    else { return nil }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let minutes =
      calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
    return minutes >= 1410 || minutes < 330 ? [.night] : [.day, .night]
  }
}
