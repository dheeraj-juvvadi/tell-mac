// Generate the macOS icon with the actual sky rendered by Tools/Sky.metal.
import AppKit

@main
struct Icon {
  static func main() throws {
    let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
    guard let sky = NSImage(contentsOfFile: "Assets/Sky.jpg") else {
      throw CocoaError(.fileReadNoSuchFile)
    }
    for size in [16, 32, 128, 256, 512] {
      for scale in [1, 2] {
        let n = size * scale
        guard
          let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0),
          let gc = NSGraphicsContext(bitmapImageRep: rep)
        else { throw CocoaError(.fileWriteUnknown) }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = gc
        let c = gc.cgContext
        c.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
        let tile = CGRect(x: 94, y: 94, width: 836, height: 836)
        let outline = CGPath(roundedRect: tile, cornerWidth: 190, cornerHeight: 190, transform: nil)
        c.saveGState()
        c.setShadow(
          offset: CGSize(width: 0, height: -10), blur: 20,
          color: NSColor.black.withAlphaComponent(0.28).cgColor)
        c.setFillColor(NSColor.white.cgColor)
        c.addPath(outline)
        c.fillPath()
        c.restoreGState()
        c.addPath(outline)
        c.clip()
        c.interpolationQuality = .high
        sky.draw(
          in: CGRect(x: -160, y: 89, width: 1344, height: 846), from: .zero, operation: .sourceOver,
          fraction: 1)
        c.addPath(outline)
        c.setStrokeColor(NSColor.white.withAlphaComponent(0.45).cgColor)
        c.setLineWidth(8)
        c.strokePath()
        c.translateBy(x: 509, y: 520)
        c.rotate(by: 0.098)
        let scale: CGFloat = n > 64 ? 4.36 : 4.7
        c.scaleBy(x: scale, y: -scale)
        c.translateBy(x: -80, y: -54)
        let far = CGPoint(x: 5, y: 31)
        let tip = CGPoint(x: 155, y: 9)
        let spine = CGPoint(x: 62, y: 61)
        let keel = CGPoint(x: 59, y: 96)
        let fold = CGPoint(x: 74, y: 65)
        let wing = CGPoint(x: 98, y: 112)
        func face(_ points: [CGPoint], _ a: NSColor, _ b: NSColor, _ from: CGPoint, _ to: CGPoint) {
          c.saveGState()
          c.addLines(between: points)
          c.closePath()
          c.clip()
          if let g = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: [a.cgColor, b.cgColor] as CFArray, locations: [0, 1])
          {
            c.drawLinearGradient(
              g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
          }
          c.restoreGState()
        }
        func rgb(_ r: Double, _ g: Double, _ b: Double) -> NSColor {
          NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: 1)
        }
        c.saveGState()
        c.setShadow(
          offset: CGSize(width: 0, height: -0.032 * CGFloat(n)), blur: 0.035 * CGFloat(n),
          color: rgb(37, 40, 83).withAlphaComponent(0.38).cgColor)
        c.addLines(between: [far, tip, wing, CGPoint(x: 80, y: 78), keel, spine])
        c.closePath()
        c.setFillColor(rgb(222, 63, 5).cgColor)
        c.fillPath()
        c.restoreGState()
        face([far, tip, spine], rgb(255, 183, 72), rgb(255, 81, 9), CGPoint(x: 75, y: 16), spine)
        face([spine, tip, keel], rgb(179, 38, 4), rgb(255, 100, 6), spine, keel)
        face([keel, tip, fold], rgb(152, 32, 2), rgb(211, 36, 4), keel, tip)
        face([tip, fold, wing], rgb(255, 155, 37), rgb(244, 50, 3), tip, wing)
        c.addLines(between: [far, tip, fold, wing])
        c.setStrokeColor(rgb(255, 208, 140).cgColor)
        c.setLineWidth(n > 64 ? 1.4 : 2.4)
        c.setLineJoin(.round)
        c.strokePath()
        NSGraphicsContext.restoreGraphicsState()
        let path = "icon_\(size)x\(size)" + (scaleName(n, size)) + ".png"
        guard let png = rep.representation(using: .png, properties: [:]) else {
          throw CocoaError(.fileWriteUnknown)
        }
        try png.write(to: output.appendingPathComponent(path))
      }
    }
  }

  static func scaleName(_ n: Int, _ size: Int) -> String { n > size ? "@2x" : "" }
}
