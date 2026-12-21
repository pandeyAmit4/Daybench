// Renders the Daybench app icon: a sunrise of day-colored rays resting on a bench.
// Usage: makeicon <out.png>   (1024×1024)
import AppKit

let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
let cs = CGColorSpaceCreateDeviceRGB()
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { NSColor(red: r, green: g, blue: b, alpha: a).cgColor }

// Squircle tile with a soft drop shadow (macOS icon grid: 824pt tile inside 1024).
let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 32, color: rgb(0, 0, 0, 0.45))
ctx.addPath(shape); ctx.setFillColor(.black); ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(shape); ctx.clip()

// Night-to-dawn sky (CoreGraphics y points up).
let sky = CGGradient(colorsSpace: cs, colors: [rgb(0.05, 0.05, 0.16), rgb(0.12, 0.07, 0.24), rgb(0.33, 0.12, 0.27)] as CFArray, locations: [0, 0.55, 1])!
ctx.drawLinearGradient(sky, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 330), options: [.drawsAfterEndLocation])

func glow(_ c: CGColor, _ p: CGPoint, _ r: CGFloat, _ a: CGFloat) {
    let g = CGGradient(colorsSpace: cs, colors: [c.copy(alpha: a)!, c.copy(alpha: 0)!] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(g, startCenter: p, startRadius: 0, endCenter: p, endRadius: r, options: [])
}

// A few stars high in the sky.
var seed: UInt64 = 11
func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
for _ in 0..<34 {
    let p = CGPoint(x: 130 + rnd() * 764, y: 640 + rnd() * 270); let r = 1.2 + rnd() * 2.4
    ctx.setFillColor(rgb(1, 1, 1, 0.25 + rnd() * 0.5))
    ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
}

// Geometry, in the same proportions as the in-app mark (unit square, y down) mapped onto the tile.
let m: CGFloat = 700                                   // mark square size
let ox = (size - m) / 2, oy = (size - m) / 2 + 8      // mark origin (top-left, y down)
func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: ox + x * m, y: size - (oy + y * m)) }
let sunC = P(0.5, 0.66)

// Horizon glow behind the sun.
glow(rgb(1, 0.62, 0.38), sunC, 380, 0.55)
glow(rgb(1, 0.4, 0.55), CGPoint(x: sunC.x, y: sunC.y - 60), 300, 0.35)

// Rays: one per stretch of the day, morning (left) to evening (right).
let rays: [(CGColor, CGFloat)] = [
    (rgb(1.00, 0.74, 0.40), 0.55), (rgb(1.00, 0.55, 0.45), 0.85), (rgb(1.00, 0.45, 0.80), 0.75),
    (rgb(0.62, 0.50, 1.00), 1.00), (rgb(0.40, 0.58, 1.00), 0.80), (rgb(0.31, 0.84, 1.00), 0.90),
    (rgb(0.30, 0.92, 0.66), 0.60)]
let inner: CGFloat = 0.235, reach: CGFloat = 0.205, width: CGFloat = 0.074
for (i, ray) in rays.enumerated() {
    let a = CGFloat.pi * (1 - (CGFloat(i) + 0.5) / CGFloat(rays.count))   // 0 = right, π = left
    let r0 = inner, r1 = inner + reach * ray.1
    let a0 = CGPoint(x: 0.5 + cos(a) * r0, y: 0.66 - sin(a) * r0)
    let a1 = CGPoint(x: 0.5 + cos(a) * r1, y: 0.66 - sin(a) * r1)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 34, color: ray.0)
    ctx.setStrokeColor(ray.0); ctx.setLineWidth(width * m); ctx.setLineCap(.round)
    ctx.move(to: P(a0.x, a0.y)); ctx.addLine(to: P(a1.x, a1.y)); ctx.strokePath()
    ctx.restoreGState()
}

// The sun, half risen above the bench.
let sunR: CGFloat = 0.165 * m
ctx.saveGState()
ctx.clip(to: CGRect(x: 0, y: sunC.y, width: size, height: size))
ctx.setShadow(offset: .zero, blur: 50, color: rgb(1, 0.7, 0.4, 0.9))
let sunGrad = CGGradient(colorsSpace: cs, colors: [rgb(1, 0.98, 0.9), rgb(1, 0.84, 0.55), rgb(1, 0.58, 0.42)] as CFArray, locations: [0, 0.5, 1])!
ctx.addEllipse(in: CGRect(x: sunC.x - sunR, y: sunC.y - sunR, width: sunR * 2, height: sunR * 2)); ctx.clip()
ctx.drawLinearGradient(sunGrad, start: CGPoint(x: sunC.x, y: sunC.y + sunR), end: sunC, options: [])
ctx.restoreGState()

// The bench: a seat plank on two legs.
func bar(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ w: CGFloat) {
    ctx.move(to: P(x0, y0)); ctx.addLine(to: P(x1, y1))
    ctx.setLineWidth(w * m); ctx.setLineCap(.round); ctx.strokePath()
}
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: rgb(0, 0, 0, 0.45))
ctx.setStrokeColor(rgb(0.97, 0.95, 1))
bar(0.24, 0.72, 0.24, 0.86, 0.062)
bar(0.76, 0.72, 0.76, 0.86, 0.062)
bar(0.10, 0.705, 0.90, 0.705, 0.085)
ctx.restoreGState()

// Glassy top highlight.
let sheen = CGGradient(colorsSpace: cs, colors: [rgb(1, 1, 1, 0.16), rgb(1, 1, 1, 0)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(sheen, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 640), options: [])
ctx.restoreGState()

// Hairline rim.
ctx.addPath(shape); ctx.setStrokeColor(rgb(1, 1, 1, 0.14)); ctx.setLineWidth(3); ctx.strokePath()

img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
