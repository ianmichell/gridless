import AppKit

/// Render a vector lightning mark at the native pixel size of each icon variant.
func render(_ pixels: Int) throws -> Data {
  guard
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
      bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
    let context = NSGraphicsContext(bitmapImageRep: bitmap)
  else { throw CocoaError(.fileWriteUnknown) }
  NSGraphicsContext.saveGraphicsState()
  defer { NSGraphicsContext.restoreGraphicsState() }
  NSGraphicsContext.current = context
  context.cgContext.scaleBy(x: CGFloat(pixels) / 100, y: CGFloat(pixels) / 100)
  let tile = NSBezierPath(
    roundedRect: NSRect(x: 7, y: 7, width: 86, height: 86), xRadius: 20, yRadius: 20)
  let mint = NSColor(srgbRed: 0.45, green: 1, blue: 0.82, alpha: 1)
  let teal = NSColor(srgbRed: 0.1, green: 0.73, blue: 0.64, alpha: 1)
  NSGradient(starting: mint, ending: teal)?.draw(in: tile, angle: -75)
  let bolt = NSBezierPath()
  bolt.move(to: NSPoint(x: 57, y: 82))
  for (x, y) in [(26, 44), (45, 44), (39, 18), (74, 57), (54, 57)] {
    bolt.line(to: NSPoint(x: x, y: y))
  }
  bolt.close()
  NSColor(srgbRed: 0.04, green: 0.11, blue: 0.13, alpha: 1).set()
  bolt.lineJoinStyle = .round
  bolt.lineWidth = 3
  bolt.fill()
  bolt.stroke()
  guard let png = bitmap.representation(using: .png, properties: [:]) else {
    throw CocoaError(.fileWriteUnknown)
  }
  return png
}

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let suffix = scale == 2 ? "@2x" : ""
    try render(size * scale).write(
      to: folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
  }
}
