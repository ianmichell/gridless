import SwiftUI

/// The parent supplies one bin per civil day or real half-hour. Missing values have a
/// hollow marker. A measured zero has a short solid line at the baseline.
struct EnergyChart: View {
  let bins: [EnergyBin]
  let flow: Flow
  let period: Period
  var compact = false
  let select: (Date) -> Void
  @State private var hovered: Int?

  private var ceiling: Double {
    let peak = bins.compactMap { $0[flow].kWh }.max() ?? 0
    guard peak > 0 else { return 1 }
    let step = pow(10.0, floor(log10(peak / 4)))
    return ceil(peak / 4 / step) * step * 4
  }

  var body: some View {
    let top = ceiling
    GeometryReader { geo in
      let gutter: CGFloat = compact ? 0 : 51
      let height = max(1, geo.size.height - (compact ? 0 : 24))
      let width = max(1, (geo.size.width - gutter) / CGFloat(max(1, bins.count)))
      ZStack(alignment: .topLeading) {
        if !compact {
          ForEach(0..<5, id: \.self) { tick in
            HStack(spacing: 10) {
              Text(
                (top * Double(4 - tick) / 4).formatted(.number.precision(.fractionLength(0...4)))
              )
              .font(.caption.monospacedDigit()).foregroundStyle(Palette.muted)
              .frame(width: gutter - 10, alignment: .trailing)
              Rectangle().fill(Palette.line).frame(height: 1)
            }.frame(height: 14).offset(y: height * CGFloat(tick) / 4 - 7)
          }
        }
        ForEach(bins.indices, id: \.self) { index in
          let bin = bins[index]
          let item = bin[flow]
          let x = gutter + CGFloat(index) * width
          let title = bin.id.uk(period.rowFormat)
          Button {
            select(bin.id)
          } label: {
            VStack(spacing: 0) {
              Spacer(minLength: 0)
              if let value = item.kWh {
                RoundedRectangle(cornerRadius: compact ? 1.5 : 3)
                  .fill(
                    LinearGradient(
                      colors: [flow.tint, flow.tint.opacity(0.64)], startPoint: .top,
                      endPoint: .bottom)
                  )
                  .frame(
                    width: max(1, min(width * 0.73, 70)),
                    height: max(2, height * CGFloat(value / top))
                  )
                  .opacity(hovered == nil || hovered == index ? 1 : 0.52)
              } else if !item.withinHistory {
                Capsule().fill(Palette.muted.opacity(0.6)).frame(width: compact ? 3 : 7, height: 1)
              } else {
                Circle().stroke(Palette.muted, lineWidth: 1).frame(width: 4, height: 4)
              }
            }.frame(width: width, height: height).contentShape(Rectangle())
          }.buttonStyle(.plain).offset(x: x)
            .accessibilityLabel(
              "\(title), \(item.kWh == nil ? "missing":item.amount+" kWh"), \(item.coverage)"
            )
            .onHover { over in
              if over { hovered = index } else if hovered == index { hovered = nil }
            }
          if !compact, let label = period.axisLabel(index, date: bin.id) {
            Text(label).font(.caption.monospacedDigit())
              .foregroundStyle(Palette.muted).frame(width: 44)
              .offset(x: x + width / 2 - 22, y: height + 10).allowsHitTesting(false)
          }
        }
        if let hovered, bins.indices.contains(hovered), !compact {
          let bin = bins[hovered]
          let item = bin[flow]
          VStack(alignment: .leading, spacing: 4) {
            Text(bin.id.uk(period.rowFormat)).foregroundStyle(Palette.muted)
            Text(
              !item.withinHistory
                ? "Outside history" : item.kWh == nil ? "No reading" : item.amount + " kWh"
            ).bold()
            if period != .day { Text(item.coverage + " intervals").font(.caption) }
          }.font(.callout.monospacedDigit()).padding(10).frame(width: 142, alignment: .leading)
            .background(Palette.base, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(flow.tint.opacity(0.4)))
            .offset(
              x: min(geo.size.width - 142, max(0, gutter + CGFloat(hovered) * width - 62)), y: -8
            )
            .allowsHitTesting(false)
        }
      }
    }
  }
}
