import Foundation

/// Presentation granularity and its drill-down rules.
enum Period: String, CaseIterable, Identifiable {
  case day = "Day"
  case week = "Week"
  case month = "Month"
  case year = "Year"
  var id: Self { self }
  var component: Calendar.Component {
    switch self {
    case .day: .day
    case .week: .weekOfYear
    case .month: .month
    case .year: .year
    }
  }
  var rowFormat: String {
    switch self {
    case .day: "HH:mm Z"
    case .week, .month: "EEE d MMM"
    case .year: "MMMM"
    }
  }
  var unit: String {
    switch self {
    case .day: "half-hour"
    case .week, .month: "day"
    case .year: "month"
    }
  }
  var frequency: String {
    switch self {
    case .day: "Half-hourly"
    case .week, .month: "Daily"
    case .year: "Monthly"
    }
  }
  func title(_ interval: DateInterval) -> String {
    let start = interval.start
    switch self {
    case .day: return start.uk("EEE d MMM yyyy")
    case .week:
      return start.uk("d MMM") + " – " + interval.end.addingTimeInterval(-1).uk("d MMM yyyy")
    case .month: return start.uk("MMMM yyyy")
    case .year: return start.uk("yyyy")
    }
  }
  func axisLabel(_ index: Int, date: Date) -> String? {
    switch self {
    case .year: return date.uk("MMM")
    case .week: return date.uk("EEE d")
    case .day: return index % 8 == 0 ? date.uk("HH:mm") : nil
    case .month: return index == 0 || (index + 1) % 5 == 0 ? date.uk("d") : nil
    }
  }
}
