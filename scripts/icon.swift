import AppKit

let dir = "apple/Assets.xcassets/AppIcon.appiconset/"
let fm = FileManager.default
var files = [[String: String]]()
let config = [16, 32, 128, 256, 512]
func draw(_ size: Int, _ scale: Int, ios: Bool) throws {
  let pixels = size * scale
  let data = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
    samplesPerPixel: ios ? 3 : 4, hasAlpha: !ios, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 32)!
  let c = NSGraphicsContext(bitmapImageRep: data)!
  NSGraphicsContext.saveGraphicsState()
  NSGraphicsContext.current = c
  let ctx = c.cgContext
  ctx.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
  let rect =
    ios
    ? NSRect(x: 0, y: 0, width: 1024, height: 1024) : NSRect(x: 90, y: 90, width: 844, height: 844)
  let b = NSBezierPath(roundedRect: rect, xRadius: ios ? 0 : 191, yRadius: ios ? 0 : 191)
  NSGradient(
    starting: NSColor(srgbRed: 0.11, green: 0.21, blue: 0.26, alpha: 1),
    ending: NSColor(srgbRed: 0.035, green: 0.045, blue: 0.1, alpha: 1))!.draw(in: b, angle: -60)
  let factor: CGFloat = ios ? 1.12 : 1
  for (r, a, sz, color) in [
    (
      CGFloat(282), CGFloat(90), CGFloat(284),
      NSColor(srgbRed: 0.35, green: 0.95, blue: 0.72, alpha: 1)
    ),
    (
      CGFloat(159), CGFloat(270), CGFloat(226),
      NSColor(srgbRed: 0.36, green: 0.76, blue: 1, alpha: 1)
    ),
  ] {
    let path = NSBezierPath()
    path.appendArc(
      withCenter: NSPoint(x: 512, y: 512), radius: r * factor, startAngle: a, endAngle: a - sz,
      clockwise: true)
    path.lineCapStyle = .round
    path.lineWidth = 77 * factor
    color.setStroke()
    path.stroke()
  }
  NSGraphicsContext.restoreGraphicsState()
  let name = (ios ? "Phone" : "Ring") + "\(pixels).png"
  try data.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: dir + name))
  var entry = ["filename": name, "idiom": ios ? "universal" : "mac", "size": "\(size)x\(size)"]
  if ios { entry["platform"] = "ios" } else { entry["scale"] = "\(scale)x" }
  files.append(entry)
}
for n in config { for scale in [1, 2] { try draw(n, scale, ios: false) } }
try draw(1024, 1, ios: true)
let object: [String: Any] = ["images": files, "info": ["version": 1, "author": "xcode"]]
try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]).write(
  to: URL(fileURLWithPath: dir + "Contents.json"))
