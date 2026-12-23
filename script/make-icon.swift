// Renders Dayleaf's app icon (a pressed leaf taped into a ruled notebook page) as the three 1024 px layers of
// App/Resources/AppIcon.icon: light, dark and tinted. The artwork is drawn here as vectors; run
// `swift script/make-icon.swift` to regenerate after changing it.
import AppKit
import CoreGraphics

struct Palette {
    var paperTop: CGColor
    var paperBottom: CGColor
    var rule: CGColor
    var gutter: CGColor
    var leafEdge: CGColor
    var leafCenter: CGColor
    var vein: CGColor
    var stem: CGColor
    var tape: CGColor
    var tapeEdge: CGColor
    var shadow: CGColor
}

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
}

let light = Palette(
    paperTop: rgb(0xF7F1E4), paperBottom: rgb(0xEBDFC9), rule: rgb(0xC9BBA2, 0.55), gutter: rgb(0x8A7A5E, 0.22),
    leafEdge: rgb(0x2F5A2E), leafCenter: rgb(0x5E8E4C), vein: rgb(0xCFE0B8, 0.55), stem: rgb(0x3A5F33),
    tape: rgb(0xFBF6EA, 0.72), tapeEdge: rgb(0xD9CCB3, 0.9), shadow: rgb(0x4A3A20, 0.28))
let dark = Palette(
    paperTop: rgb(0x2C2822), paperBottom: rgb(0x1E1B17), rule: rgb(0x5A5244, 0.6), gutter: rgb(0x000000, 0.35),
    leafEdge: rgb(0x557F48), leafCenter: rgb(0x8DB77A), vein: rgb(0x1F2A1A, 0.55), stem: rgb(0x6E9561),
    tape: rgb(0xE8DFCB, 0.30), tapeEdge: rgb(0xBDB09A, 0.35), shadow: rgb(0x000000, 0.55))
let tinted = Palette(
    paperTop: rgb(0x1A1A1A), paperBottom: rgb(0x141414), rule: rgb(0x3A3A3A, 0.7), gutter: rgb(0x000000, 0.3),
    leafEdge: rgb(0xBFBFBF), leafCenter: rgb(0xF2F2F2), vein: rgb(0x3A3A3A, 0.55), stem: rgb(0xCFCFCF),
    tape: rgb(0xFFFFFF, 0.22), tapeEdge: rgb(0xFFFFFF, 0.3), shadow: rgb(0x000000, 0.5))

let size = 1024.0

/// The leaf in its own coordinates: base at (0, 0), tip at (length, 0), slightly curved like a pressed leaf.
struct LeafShape {
    let length = 640.0
    let width = 168.0 // half width at the widest point
    func bend(_ t: Double) -> Double { -34 * sin(.pi * t) }

    func edge(_ t: Double, side: Double) -> CGPoint {
        // Fuller near the base, a long taper to the tip, a little asymmetry between the halves.
        let profile = pow(sin(.pi * pow(t, 0.72)), 1.05) * (side > 0 ? 1.0 : 0.92)
        let x = t * length
        return CGPoint(x: x, y: bend(t) + side * width * profile)
    }

    var outline: CGPath {
        let path = CGMutablePath()
        let steps = 120
        path.move(to: CGPoint(x: 0, y: 0))
        for i in 1...steps { path.addLine(to: edge(Double(i) / Double(steps), side: 1)) }
        for i in stride(from: steps - 1, through: 1, by: -1) { path.addLine(to: edge(Double(i) / Double(steps), side: -1)) }
        path.closeSubpath()
        return path
    }

    func midrib(from t0: Double = 0, to t1: Double = 0.97) -> CGPath {
        let path = CGMutablePath()
        let steps = 60
        for i in 0...steps {
            let t = t0 + (t1 - t0) * Double(i) / Double(steps)
            let p = CGPoint(x: t * length, y: bend(t))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }

    /// Side veins: leave the midrib and sweep toward the tip, stopping short of the edge.
    func veins() -> [CGPath] {
        var paths: [CGPath] = []
        let starts: [Double] = [0.12, 0.24, 0.36, 0.48, 0.60, 0.72]
        for (n, t) in starts.enumerated() {
            for side in [1.0, -1.0] {
                let start = CGPoint(x: t * length, y: bend(t))
                let reach = min(0.18, 0.95 - t)
                let endT = t + reach
                var end = edge(endT, side: side)
                end.y = bend(endT) + (end.y - bend(endT)) * 0.82
                let control = CGPoint(x: start.x + (end.x - start.x) * 0.22, y: start.y + (end.y - start.y) * 0.62)
                let path = CGMutablePath()
                path.move(to: start)
                path.addQuadCurve(to: end, control: control)
                paths.append(path)
                _ = n
            }
        }
        return paths
    }
}

func render(_ palette: Palette, to url: URL) throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
    // CoreGraphics is y-up; flip so the drawing below is in y-down page coordinates.
    ctx.translateBy(x: 0, y: size)
    ctx.scaleBy(x: 1, y: -1)

    // Paper.
    let paper = CGGradient(colorsSpace: space, colors: [palette.paperTop, palette.paperBottom] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(paper, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: size), options: [])

    // Ruled lines.
    ctx.setStrokeColor(palette.rule)
    ctx.setLineWidth(4)
    var y = 196.0
    while y < size {
        ctx.move(to: CGPoint(x: 0, y: y))
        ctx.addLine(to: CGPoint(x: size, y: y))
        y += 92
    }
    ctx.strokePath()

    // The notebook's gutter: a soft shade down the left edge.
    let gutter = CGGradient(colorsSpace: space, colors: [palette.gutter, palette.gutter.copy(alpha: 0)!] as CFArray,
                            locations: [0, 1])!
    ctx.drawLinearGradient(gutter, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 150, y: 0), options: [])

    // The leaf, laid diagonally from lower left to upper right.
    let leaf = LeafShape()
    ctx.saveGState()
    ctx.translateBy(x: 300, y: 724)
    ctx.rotate(by: -.pi / 4.2)
    ctx.scaleBy(x: 1.1, y: 1.1)

    // Stem.
    let stem = CGMutablePath()
    stem.move(to: CGPoint(x: 6, y: 0))
    stem.addQuadCurve(to: CGPoint(x: -128, y: 22), control: CGPoint(x: -60, y: -4))
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 4, height: 8), blur: 14, color: palette.shadow)
    ctx.addPath(stem)
    ctx.setStrokeColor(palette.stem)
    ctx.setLineWidth(15)
    ctx.setLineCap(.round)
    ctx.strokePath()
    ctx.restoreGState()

    // Blade with a soft shadow: pressed leaves lie flat, so the shadow is close.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 6, height: 12), blur: 26, color: palette.shadow)
    ctx.addPath(leaf.outline)
    ctx.setFillColor(palette.leafEdge)
    ctx.fillPath()
    ctx.restoreGState()

    // Lighter toward the midrib.
    ctx.saveGState()
    ctx.addPath(leaf.outline)
    ctx.clip()
    let fill = CGGradient(colorsSpace: space,
                          colors: [palette.leafCenter, palette.leafCenter.copy(alpha: 0.55)!, palette.leafEdge.copy(alpha: 0)!] as CFArray,
                          locations: [0, 0.55, 1])!
    for t in stride(from: 0.0, through: 1.0, by: 0.02) {
        let center = CGPoint(x: t * leaf.length, y: leaf.bend(t))
        let radius = leaf.width * sin(.pi * pow(t, 0.72)) * 0.95 + 8
        ctx.drawRadialGradient(fill, startCenter: center, startRadius: 0, endCenter: center, endRadius: radius, options: [])
    }
    // Veins.
    ctx.setStrokeColor(palette.vein)
    ctx.setLineCap(.round)
    ctx.setLineWidth(4)
    for vein in leaf.veins() {
        ctx.addPath(vein)
        ctx.strokePath()
    }
    ctx.setLineWidth(7)
    ctx.addPath(leaf.midrib())
    ctx.strokePath()
    ctx.restoreGState()

    // A strip of paper tape across the stem holds the leaf in the notebook.
    ctx.saveGState()
    ctx.translateBy(x: -34, y: 4)
    ctx.rotate(by: .pi / 2.3)
    let tape = CGRect(x: -88, y: -34, width: 176, height: 68)
    ctx.setShadow(offset: CGSize(width: 0, height: 4), blur: 10, color: palette.shadow.copy(alpha: palette.shadow.alpha * 0.5)!)
    ctx.addPath(CGPath(rect: tape, transform: nil))
    ctx.setFillColor(palette.tape)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.restoreGState()

    guard let image = ctx.makeImage() else { return }
    let rep = NSBitmapImageRep(cgImage: image)
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "App/Resources/AppIcon.icon")
let assets = root.appendingPathComponent("Assets")
try FileManager.default.createDirectory(at: assets, withIntermediateDirectories: true)
try render(light, to: assets.appendingPathComponent("light.png"))
try render(dark, to: assets.appendingPathComponent("dark.png"))
try render(tinted, to: assets.appendingPathComponent("tinted.png"))
let json = """
{
  "groups" : [
    {
      "layers" : [
        {
          "glass" : false,
          "image-name-specializations" : [
            { "value" : "light.png" },
            { "appearance" : "dark", "value" : "dark.png" },
            { "appearance" : "tinted", "value" : "tinted.png" }
          ],
          "name" : "Pressed leaf"
        }
      ],
      "shadow" : { "kind" : "none", "opacity" : 0 },
      "specular" : false,
      "translucency" : { "enabled" : false, "value" : 0 }
    }
  ],
  "supported-platforms" : {
    "squares" : [ "macOS" ]
  }
}
"""
try json.write(to: root.appendingPathComponent("icon.json"), atomically: true, encoding: .utf8)
print("Wrote \(root.path)")
