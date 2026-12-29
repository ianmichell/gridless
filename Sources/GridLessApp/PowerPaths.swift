import SwiftUI

/// Signed flow on each branch of a shared bus. Dots track direction, not energy quantities.
struct PowerPaths: View {
  let site: SiteSnapshot?
  let grid: GridPower?
  let connected: Bool
  let chargerWatts: Double?
  let chargerTime: Date
  let now: Date
  let reduced: Bool

  /// Suppress arrows when the displayed whole-watt value rounds to zero.
  nonisolated static func visiblePower(_ watts: Double?) -> Double? {
    guard let watts, abs(watts) >= 0.5 else { return nil }
    return watts
  }

  var body: some View {
    Canvas { context, size in
      let scale = min(size.width / 600, size.height / 225)
      context.translateBy(x: (size.width - 600 * scale) / 2, y: (size.height - 225 * scale) / 2)
      context.scaleBy(x: scale, y: scale)
      let violet = Color(red: 0.8, green: 0.68, blue: 1)
      let steel = Color(red: 0.45, green: 0.61, blue: 0.68)
      let ice = Color(red: 0.84, green: 0.92, blue: 0.95)
      func tile(_ values: [Double], _ color: Color) {
        var p = Path()
        p.addLines(
          stride(from: 0, to: values.count, by: 2).map {
            CGPoint(x: values[$0], y: values[$0 + 1])
          })
        p.closeSubpath()
        context.fill(p, with: .color(color))
      }
      func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat, _ color: Color)
      {
        context.fill(
          Path(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerRadius: r),
          with: .color(color))
      }

      // Battery cabinet, with a separate state-of-charge strip.
      tile([163, 113, 207, 95, 251, 113, 206, 131], steel.opacity(0.28))
      tile([178, 42, 192, 36, 237, 51, 223, 57], ice)
      tile([223, 57, 237, 51, 237, 110, 223, 117], steel)
      tile([178, 42, 223, 57, 223, 117, 178, 102], Color(white: 0.91))
      tile([184, 54, 216, 65, 216, 69, 184, 58], steel)
      if let percent = site?.charge {
        let f = min(1, max(0, percent / 100))
        tile([184, 54, 184 + 32 * f, 54 + 11 * f, 184 + 32 * f, 58 + 11 * f, 184, 58], .teal)
        context.draw(
          Text(String(format: "%.0f%%", percent)).font(.system(size: 13, weight: .bold))
            .foregroundColor(Palette.base), at: CGPoint(x: 201, y: 85))
      }
      // Charging pedestal and looped cable.
      tile([263, 117, 295, 103, 327, 117, 295, 132], steel.opacity(0.3))
      box(289, 71, 12, 48, 2, steel)
      box(276, 43, 37, 51, 9, ice)
      box(280, 47, 29, 41, 7, Palette.base)
      tile([296, 52, 286, 69, 293, 69, 290, 82, 303, 62, 296, 62], violet)
      var cable = Path()
      cable.move(to: CGPoint(x: 310, y: 79))
      cable.addCurve(
        to: CGPoint(x: 317, y: 64), control1: CGPoint(x: 344, y: 148),
        control2: CGPoint(x: 345, y: 58))
      context.stroke(cable, with: .color(steel), lineWidth: 3)
      if connected {
        var lead = Path()
        lead.move(to: CGPoint(x: 323, y: 85))
        lead.addCurve(
          to: CGPoint(x: 338, y: 109), control1: CGPoint(x: 314, y: 122),
          control2: CGPoint(x: 327, y: 124))
        context.stroke(lead, with: .color(violet), lineWidth: 3)
        tile([335, 105, 346, 91, 373, 91, 386, 104], ice)
        tile([341, 103, 349, 94, 360, 94, 360, 103], Palette.base)
        tile([363, 94, 372, 94, 381, 103, 363, 103], Palette.base)
        box(329, 103, 65, 15, 5, ice)
        for x in [338, 375] {
          box(CGFloat(x), 111, 12, 12, 6, Palette.base)
          box(CGFloat(x + 3), 114, 6, 6, 3, steel)
        }
        box(330, 106, 4, 4, 1, violet)
      }
      // Photovoltaic modules follow the roof pitch.
      for column in 0..<4 {
        for row in 0..<3 {
          let x = Double(463 + column * 16 + row * 11)
          let y = Double(48 - column * 6 + row * 18)
          tile([x, y, x + 14, y - 5, x + 24, y + 10, x + 10, y + 16], Palette.blue.opacity(0.4))
        }
      }
      func branch(_ a: CGPoint, _ b: CGPoint, _ value: Double?, _ tint: Color, _ stamp: Date?) {
        var path = Path()
        path.move(to: a)
        path.addLine(to: b)
        context.stroke(path, with: .color(steel.opacity(0.32)), lineWidth: 2)
        guard let value = Self.visiblePower(value), let stamp else { return }
        let forward = value > 0
        let fresh = now.timeIntervalSince(stamp) < 3600
        let color = tint.opacity(fresh ? 1 : 0.45)
        context.stroke(path, with: .color(color.opacity(0.12)), lineWidth: 9)
        context.stroke(path, with: .color(color), lineWidth: 2)
        if fresh && !reduced {
          let phase =
            CGFloat(now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2)) * 17
          context.stroke(
            path, with: .color(.white),
            style: StrokeStyle(
              lineWidth: 4, lineCap: .round, dash: [1, 33], dashPhase: forward ? -phase : phase))
        }
        var arrow = context
        arrow.translateBy(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
        arrow.rotate(by: .radians(atan2(b.y - a.y, b.x - a.x) + (forward ? 0 : .pi)))
        var head = Path()
        head.addLines([CGPoint(x: -4, y: -5), CGPoint(x: 2, y: 0), CGPoint(x: -4, y: 5)])
        arrow.stroke(
          head, with: .color(color),
          style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
      }
      let bus = CGPoint(x: 260, y: 168)
      branch(CGPoint(x: 130, y: 168), bus, grid?.watts, Palette.blue, grid?.date)
      branch(bus, CGPoint(x: 404, y: 168), site?.watts("load"), Palette.mint, site?.date)
      branch(
        CGPoint(x: 205, y: 123), bus, site?.watts("battery"), Palette.mint,
        site?.date)
      branch(
        bus, CGPoint(x: 295, y: 128), chargerWatts, violet,
        chargerTime)
      branch(
        CGPoint(x: 466, y: 57), CGPoint(x: 362, y: 57), site?.watts("solar"), Palette.amber,
        site?.date)
      branch(
        CGPoint(x: 362, y: 57), CGPoint(x: 362, y: 125), site?.watts("solar"), Palette.amber,
        site?.date)
      branch(CGPoint(x: 362, y: 125), bus, site?.watts("solar"), Palette.amber, site?.date)
      box(253, 161, 14, 14, 7, Palette.base)
      box(256, 164, 8, 8, 4, ice)
    }.accessibilityHidden(true)
  }
}
