// Draws App/AppIcon.icns. Run it from the repository folder: swift scripts/make-icon.swift
import AppKit

let canvas: CGFloat = 1024
let plate = NSRect(x: 100, y: 100, width: 824, height: 824)
let plateRadius: CGFloat = 185
let ringWidth: CGFloat = 78
let ring = plate.insetBy(dx: 190, dy: 190)

func draw() {
  let shape = NSBezierPath(roundedRect: plate, xRadius: plateRadius, yRadius: plateRadius)
  let top = NSColor(srgbRed: 0.16, green: 0.20, blue: 0.32, alpha: 1)
  let bottom = NSColor(srgbRed: 0.05, green: 0.07, blue: 0.13, alpha: 1)
  NSGradient(starting: top, ending: bottom)?.draw(in: shape, angle: -90)

  let track = NSBezierPath(ovalIn: ring)
  track.lineWidth = ringWidth
  NSColor.white.withAlphaComponent(0.16).setStroke()
  track.stroke()

  let free = NSBezierPath()
  free.appendArc(
    withCenter: NSPoint(x: ring.midX, y: ring.midY), radius: ring.width / 2,
    startAngle: 90, endAngle: -150, clockwise: true)
  free.lineWidth = ringWidth
  free.lineCapStyle = .round
  NSColor(srgbRed: 0.30, green: 0.84, blue: 0.66, alpha: 1).setStroke()
  free.stroke()
}

func png(side: Int) -> Data {
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
  NSGraphicsContext.current?.cgContext.scaleBy(x: CGFloat(side) / canvas, y: CGFloat(side) / canvas)
  draw()
  return bitmap.representation(using: .png, properties: [:])!
}

let iconset = FileManager.default.temporaryDirectory
  .appendingPathComponent("\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for points in [16, 32, 128, 256, 512] {
  try png(side: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
  try png(side: points * 2)
    .write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
}
let convert = Process()
convert.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
convert.arguments = ["-c", "icns", iconset.path, "-o", "App/AppIcon.icns"]
try convert.run()
convert.waitUntilExit()
exit(convert.terminationStatus)
