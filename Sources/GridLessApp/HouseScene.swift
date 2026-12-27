import SwiftUI

/// An illustrative grid boundary. Arrows describe the two measured directions over a day.
/// Nothing here infers instantaneous power, generation or battery state.
struct HouseScene: View {
  var body: some View {
    Canvas { context, size in
      let scale = min(size.width / 600, size.height / 225)
      context.translateBy(x: (size.width - 600 * scale) / 2, y: (size.height - 225 * scale) / 2)
      context.scaleBy(x: scale, y: scale)
      let steel = Color(red: 0.39, green: 0.53, blue: 0.60)
      let ice = Color(red: 0.73, green: 0.86, blue: 0.89)
      let glass = Color(red: 0.12, green: 0.25, blue: 0.30)
      let shadow = Color(red: 0.06, green: 0.11, blue: 0.15)
      func line(_ points: [CGPoint], _ color: Color, _ width: CGFloat = 1) {
        var p = Path()
        p.addLines(points)
        context.stroke(
          p, with: .color(color),
          style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
      }
      func facet(_ values: [CGFloat], _ color: Color) {
        var p = Path()
        p.addLines(
          stride(from: 0, to: values.count, by: 2).map { CGPoint(x: values[$0], y: values[$0 + 1]) }
        )
        p.closeSubpath()
        context.fill(p, with: .color(color))
      }
      func stroke(_ values: [CGFloat], _ color: Color, _ width: CGFloat = 1) {
        line(
          stride(from: 0, to: values.count, by: 2).map {
            CGPoint(x: values[$0], y: values[$0 + 1])
          }, color, width)
      }
      for i in -5...22 {
        let x = CGFloat(i * 36)
        stroke([x, 220, x + 180, 130], steel.opacity(0.10))
        stroke([x, 220, x - 180, 130], steel.opacity(0.10))
      }
      // Lattice transmission tower and its insulators.
      facet([30, 167, 84, 143, 142, 168, 86, 193], glass)
      facet([30, 167, 86, 193, 142, 168, 142, 173, 86, 198, 30, 172], shadow)
      stroke([48, 168, 84, 28, 121, 168], ice, 3)
      stroke([59, 168, 84, 28, 109, 168], steel, 2)
      stroke([53, 149, 110, 129, 66, 108, 99, 86, 77, 65, 88, 48], steel, 1.8)
      stroke([115, 149, 59, 129, 102, 108, 70, 86, 92, 65, 80, 48], ice.opacity(0.8), 1.8)
      for n in 0...2 {
        let y = CGFloat(56 + n * 25)
        let span = CGFloat(32 + n * 8)
        stroke([84 - span, y, 84, y - 10, 84 + span, y, 84 - span, y], ice, 2)
        for x in [84 - span, 84 + span] {
          stroke([x, y, x, y + 10], steel, 2)
          stroke([x - 2, y + 9, x + 2, y + 9], Palette.mint, 2)
        }
      }
      // Plot, side wall, gable, intersecting roof planes and window lights.
      facet([376, 154, 471, 112, 588, 154, 480, 206], glass)
      facet([376, 154, 480, 206, 588, 154, 588, 161, 480, 214, 376, 161], shadow)
      facet([396, 151, 464, 123, 562, 152, 477, 192], steel.opacity(0.48))
      facet([417, 145, 417, 86, 502, 54, 502, 114], steel)
      facet([417, 145, 495, 180, 495, 114, 456, 59, 417, 86], ice)
      facet([495, 180, 564, 149, 564, 85, 495, 114], steel)
      facet([409, 90, 453, 45, 527, 17, 486, 56], glass)
      facet([453, 45, 527, 17, 574, 81, 496, 119], shadow)
      for i in 1...7 {
        let f = CGFloat(i) / 8
        stroke([453 + 74 * f, 45 - 28 * f, 496 + 78 * f, 119 - 38 * f], steel.opacity(0.47), 1.3)
      }
      stroke([409, 90, 453, 45, 496, 119, 574, 81], ice, 3)
      stroke([453, 45, 527, 17, 574, 81], steel, 2)
      facet([437, 95, 459, 105, 459, 164, 437, 154], shadow)
      facet([441, 102, 455, 108, 455, 139, 441, 133], Palette.amber)
      facet([468, 116, 486, 124, 486, 149, 468, 141], glass)
      facet([470, 120, 483, 126, 483, 145, 470, 139], Palette.amber.opacity(0.9))
      facet([505, 124, 553, 103, 553, 144, 505, 165], glass)
      for n in 0...2 {
        let x = CGFloat(508 + n * 15)
        let y = CGFloat(126 - n * 7)
        facet([x, y, x + 12, y - 5, x + 12, y + 28, x, y + 33], n == 2 ? ice : Palette.amber)
      }
      facet([439, 156, 458, 165, 426, 178, 408, 169], steel)
      for (x, y, h) in [(395.0, 153.0, 42.0), (410, 161, 31), (564, 159, 36), (545, 171, 22)] {
        stroke([x, y, x, y - h / 2], steel, 2)
        facet([x, y - h, x - 10, y - 6, x, y - 2], Palette.mint.opacity(0.63))
        facet([x, y - h, x + 10, y - 6, x, y - 2], Palette.mint.opacity(0.27))
      }
      for (y, tint) in [(94.0, Palette.mint), (134.0, Palette.amber)] {
        stroke([153, y, 369, y], tint.opacity(0.14), 7)
        stroke([153, y, 369, y], tint, 1.6)
        let x = y == 94 ? 369.0 : 153.0
        let dx = y == 94 ? -9.0 : 9.0
        stroke([x + dx, y - 5, x, y, x + dx, y + 5], tint, 2.4)
      }
    }.accessibilityHidden(true)
  }
}

struct BoundaryDiagram: View {
  let energy: EnergyBin
  let inspect: (Flow) -> Void
  var body: some View {
    GeometryReader { geo in
      let scale = min(geo.size.width / 600, geo.size.height / 225)
      ZStack {
        HouseScene()
        ForEach(Flow.allCases) { kind in
          Button {
            inspect(kind)
          } label: {
            VStack(spacing: 2) {
              Text(kind.rawValue.uppercased()).eyebrow()
              Text(energy[kind].amount + " kWh").font(
                .system(size: min(24, 19 * scale), weight: .semibold, design: .rounded)
              ).foregroundStyle(kind.tint)
            }.padding(.horizontal, 4)
          }.buttonStyle(.plain).offset(x: -39 * scale, y: (kind == .incoming ? -47 : 51) * scale)
        }
      }
    }.aspectRatio(600 / 225, contentMode: .fit)
  }
}
