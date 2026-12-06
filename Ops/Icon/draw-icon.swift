// Draws the ReefVista icon (like Server/Public/icon-512.png: turquoise gradient, wave, white drop) as a vector.
// Usage: swift Ops/Icon/draw-icon.swift <output.png> <pixel> <mac|linux|voll>  (mac = macOS tile with margin and shadow,
//        linux = rounded tile with a small margin for GNOME/KDE, voll = full square)
// Produces the images in ReefVista/Assets.xcassets/AppIcon.appiconset (16 to 1024 px) and Linux/client/icons.
import AppKit
let args = CommandLine.arguments
let output = args[1], n = CGFloat(Double(args[2])!), mac = args[3] == "mac", linux = args[3] == "linux"
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: Int(n), height: Int(n), bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
// Coordinates as in the original (512 × 512, y pointing down)
ctx.translateBy(x: 0, y: n); ctx.scaleBy(x: 1, y: -1)
// macOS grid: 824 of 1024 px, margin for the shadow; Linux: 120 of 128 px (GNOME icons fill most of the 128 px grid)
let margin: CGFloat = mac ? n * 100 / 1024 : linux ? n * 4 / 128 : 0
let k = (n - 2 * margin) / 512
func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(colorSpace: cs, components: [r/255, g/255, b/255, a])! }
let tile = CGRect(x: margin, y: margin, width: n - 2 * margin, height: n - 2 * margin)
// Corner radius: macOS 22.37 % of the tile (Apple template); Linux 16 % (softly rounded, like many GNOME app icons; own choice)
let radius = tile.width * (mac ? 0.2237 : 0.16)
let form = mac || linux ? CGPath(roundedRect: tile, cornerWidth: radius, cornerHeight: radius, transform: nil) : CGPath(rect: tile, transform: nil)
if mac {   // soft shadow under the tile
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: n * 10 / 1024), blur: n * 22 / 1024, color: color(0, 0, 0, 0.30))
    ctx.addPath(form); ctx.setFillColor(color(20, 110, 140)); ctx.fillPath()
    ctx.restoreGState()
}
ctx.saveGState()
ctx.addPath(form); ctx.clip()
ctx.translateBy(x: margin, y: margin); ctx.scaleBy(x: k, y: k)
// Background: measured in Server/Public/icon-512.png, y=0 (51,178,204), linear to y=352 (21,108,142); extended to y=512
let history = CGGradient(colorsSpace: cs, colors: [color(51, 178, 204), color(7, 76, 114)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(history, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: 512), options: [])
// Wave (edge measured: 358 left, 343 at x≈100, 373 at x≈400, 363 right)
let wave = CGMutablePath()
wave.move(to: CGPoint(x: -2, y: 358))
wave.addCurve(to: CGPoint(x: 250, y: 356), control1: CGPoint(x: 45, y: 340), control2: CGPoint(x: 160, y: 334))
wave.addCurve(to: CGPoint(x: 514, y: 362), control1: CGPoint(x: 330, y: 376), control2: CGPoint(x: 440, y: 383))
wave.addLine(to: CGPoint(x: 514, y: 514)); wave.addLine(to: CGPoint(x: -2, y: 514)); wave.closeSubpath()
ctx.saveGState(); ctx.addPath(wave); ctx.clip()
// Wave colour measured in icon-512.png: y=384 (61,129,158), y=508 (53,109,141) → extended to y=345 and y=512
let wv = CGGradient(colorsSpace: cs, colors: [color(64, 135, 163), color(53, 108, 140)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(wv, start: CGPoint(x: 0, y: 345), end: CGPoint(x: 0, y: 512), options: [])
ctx.restoreGState()
// Drop: tip (256, 95), circle centre (256, 281.5), radius 102
let r: CGFloat = 102, m = CGPoint(x: 256, y: 281.5)
let drops = CGMutablePath()
drops.move(to: CGPoint(x: 256, y: 95))
drops.addCurve(to: CGPoint(x: m.x - r, y: m.y), control1: CGPoint(x: 236, y: 165), control2: CGPoint(x: m.x - r, y: 196))
drops.addArc(center: m, radius: r, startAngle: .pi, endAngle: 0, clockwise: true)
drops.addCurve(to: CGPoint(x: 256, y: 95), control1: CGPoint(x: m.x + r, y: 196), control2: CGPoint(x: 276, y: 165))
drops.closeSubpath()
ctx.addPath(drops); ctx.setFillColor(color(255, 255, 255)); ctx.fillPath()
ctx.restoreGState()
let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output))
