import Foundation
import GridLessCore

/// Reports use kWh for interval totals and show gaps explicitly.
enum Reports {
  static func display(
    _ report: GridReport, command: String, direction: String, date: String?,
    history: TariffHistory? = nil, prices: [TariffPeriod] = []
  )
    throws
  {
    let local = DateFormatter()
    local.locale = Locale(identifier: "en_GB_POSIX")
    local.timeZone = TimeZone(identifier: "Europe/London")
    local.dateFormat = "yyyy-MM-dd"
    func instant(_ epoch: Int64) -> Date { Date(timeIntervalSince1970: Double(epoch)) }
    let days = report.week.days.filter { day in
      date == nil || date == local.string(from: instant(day.lowerBound))
    }
    guard !days.isEmpty else { throw SampleError.outsideWeek }
    print("Grid \(direction) · Europe/London · kWh")
    if command == "inspect" {
      local.dateFormat = "yyyy-MM-dd HH:mm Z"
      print(
        "Interval start (local)     UTC start                   kWh"
          + (prices.isEmpty ? "" : "    published p/kWh"))
      for day in days {
        for slot in report.slots(in: day) {
          let time = instant(slot)
          let value = report.samples[slot].map { String(format: "%8.3f", $0) } ?? " missing"
          let rate = history?.publishedRate(at: slot, prices: prices)
          let suffix = prices.isEmpty ? "" : "    " + (rate.map { String(describing: $0) } ?? "—")
          print("\(local.string(from:time))   \(time.ISO8601Format())   \(value)\(suffix)")
        }
      }
    }
    let daily = days.map { day in report.slots(in: day).compactMap { report.samples[$0] } }
    let peak = daily.map { $0.reduce(0, +) }.max() ?? 0
    for (day, values) in zip(days, daily) {
      let count = day.count / 1800
      let amount = values.reduce(0, +)
      let label = values.isEmpty ? "      —" : String(format: "%7.3f", amount)
      let width = peak > 0 ? Int((amount / peak * 30).rounded()) : 0
      let bar = command == "chart" ? String(repeating: "█", count: width) : ""
      let status = values.count == count ? "" : " incomplete"
      print(
        "\(local.string(from:instant(day.lowerBound)))  \(label)  \(values.count)/\(count)  \(bar)\(status)"
      )
    }
    let all = daily.flatMap { $0 }
    if !all.isEmpty {
      print(String(format: "Observed total %.3f kWh", all.reduce(0, +)))
    }
  }
}
