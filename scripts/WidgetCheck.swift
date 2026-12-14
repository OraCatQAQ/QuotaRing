import AppKit
import SwiftUI
import WidgetKit

@main
struct WidgetCheck {
  @MainActor static func main() async throws {
    let source = Source()
    let entry: QuotaEntry = await withCheckedContinuation { ch in
      Task { ch.resume(returning: await source.read()) }
    }
    guard entry.data.updated > 0 && !entry.offline else {
      fatalError("Start QuotaRing before rendering")
    }
    for small in [true, false] {
      let grid = WidgetGrid(entry: entry, small: small)
        .frame(width: small ? 164 : 344, height: 164)
        .background(Palette.background)
        .clipShape(RoundedRectangle(cornerRadius: 24))
      let renderer = ImageRenderer(content: grid)
      renderer.scale = 3
      guard let cg = renderer.cgImage else { fatalError("Could not render") }
      let bitmap = NSBitmapImageRep(cgImage: cg)
      let file = small ? "dist/预览/Mac小组件.png" : "dist/预览/Mac中组件.png"
      try bitmap.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
    }
  }
}
