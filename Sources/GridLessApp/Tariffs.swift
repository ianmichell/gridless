import GridLessCore
import SwiftUI

struct Price: Identifiable {
  let flow: Flow
  let band: RateBand
  let rate: TariffPeriod
  var name: String { flow.rawValue + " · " + band.title }
  var id: String { name }
  var gross: String { rate.pencePerKWh.description }
}
extension DashboardData {
  var prices: [Price] {
    tariffs.flatMap { meter in
      meter.published(at: latest).map { Price(flow: meter.flow, band: $0.0, rate: $0.1) }
    }
  }
}
struct Tariffs: View {
  let data: DashboardData
  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      Text("Published rates at " + data.latest.uk("d MMM yyyy · HH:mm") + " UK time").font(
        .headline)
      Text("Pence per kWh. Excludes standing charges, smart slot adjustments and rewards.")
        .foregroundStyle(Palette.muted)
      if data.prices.isEmpty { Text("No matching unit rates saved.") }
      Grid(alignment: .leading, horizontalSpacing: 36, verticalSpacing: 12) {
        GridRow {
          Text("Band")
          Text("Ex VAT")
          Text("VAT")
          Text("Inc VAT")
        }.foregroundStyle(Palette.muted)
        ForEach(data.prices) { price in
          GridRow {
            Text(price.name).foregroundStyle(price.flow.tint)
            Text(price.rate.excludingVATPencePerKWh?.description ?? "—")
            Text(price.rate.vatPencePerKWh?.description ?? "—")
            Text(price.gross).bold()
          }
        }
      }.monospacedDigit()
    }.frame(maxWidth: .infinity, alignment: .leading).padding(22).panel()
    ForEach(data.tariffs) { meter in
      VStack(alignment: .leading, spacing: 14) {
        Text(meter.flow.rawValue + " agreements · " + meter.provider).font(.headline)
          .foregroundStyle(meter.flow.tint)
        ForEach(meter.history.agreements.indices, id: \.self) { index in
          let agreement = meter.history.agreements[index]
          HStack {
            Text(agreement.code)
            Spacer()
            Text(
              agreement.start.uk("d MMM yyyy") + " – " + (agreement.end?.uk("d MMM yyyy") ?? "Open")
            ).foregroundStyle(Palette.muted)
          }
        }
      }.padding(22).panel()
    }
  }
}
