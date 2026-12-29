import Foundation
import GridLessCore

/// A continuous prefix from local midnight. A gap ends the total instead of implying zero.
struct DayCost {
  let through: Date
  let importKWh: Double
  let pence: ClosedRange<Decimal>?

  init?(day: SiteDay, now: Date, tariffs: [MeterTariff]) {
    guard now >= day.date, now < day.date.addingTimeInterval(Double(day.seconds)) else {
      return nil
    }
    let samples = day.samples.filter {
      $0.point.channel == "site-grid" && $0.direction == .inbound
    }.sorted { $0.startUTC < $1.startUTC }
    var cursor = day.id.start
    var wh = 0.0
    var total: ClosedRange<Decimal>? = 0...0
    for sample in samples {
      let quantity = sample.quantity
      guard sample.startUTC == cursor, quantity.seconds == 300,
        quantity.kind == .intervalTotal, quantity.metric == .electricalEnergy,
        sample.origin == .measured, quantity.value >= 0,
        Double(cursor + 300) <= now.timeIntervalSince1970
      else { break }
      let start = Date(timeIntervalSince1970: Double(cursor))
      wh += quantity.value
      if quantity.value > 0 {
        if let subtotal = total,
          let rates = MeterTariff.rates(
            using: tariffs, flow: .incoming, at: start, duration: 300)
        {
          let kWh = Decimal(quantity.value) / 1000
          let minimum = subtotal.lowerBound + rates.lowerBound * kWh
          let maximum = subtotal.upperBound + rates.upperBound * kWh
          total = minimum...maximum
        } else {
          total = nil
        }
      }
      cursor += 300
    }
    guard cursor > day.id.start else { return nil }
    through = Date(timeIntervalSince1970: Double(cursor))
    importKWh = wh / 1000
    pence = total
  }

  var label: String {
    let energy = String(format: "%.2f kWh", importKWh)
    return "Import to " + through.uk("HH:mm") + " · " + energy + " · "
      + (pence.map { "est. " + $0.pounds } ?? "rate unavailable")
  }
}
