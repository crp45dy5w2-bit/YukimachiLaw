// 天秤の皿に雪の結晶がのっているアプリアイコン (1024x1024 PNG) を描く。
// 使い方: swift Tools/make_icon.swift <出力先.png>
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }
let blue = rgb(0.40, 0.50, 0.66), pale = rgb(0.62, 0.70, 0.82)

// 背景：上は白、下はほんのり青い雪の日の空
let bg = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: [rgb(1, 1, 1), rgb(0.86, 0.90, 0.96)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(bg, start: CGPoint(x: 0, y: size), end: .zero, options: [])

// すみに小さな雪の粒
var seed: UInt64 = 7
func rnd() -> CGFloat {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return CGFloat(seed >> 33) / CGFloat(UInt32.max >> 1)
}
ctx.setFillColor(rgb(0.62, 0.68, 0.78, 0.35))
for _ in 0..<40 {
    let x = rnd() * size, y = rnd() * size, r = 6 + rnd() * 10
    if hypot(x - size / 2, y - size / 2) < 520 { continue }
    ctx.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
}

func flake(_ c: CGPoint, _ R: CGFloat, _ w: CGFloat) {
    ctx.setStrokeColor(blue); ctx.setLineWidth(w)
    for i in 0..<6 {
        let a = CGFloat(i) * .pi / 3 + .pi / 2
        ctx.move(to: c); ctx.addLine(to: CGPoint(x: c.x + cos(a) * R, y: c.y + sin(a) * R))
        for (at, len) in [(0.45, 0.24), (0.75, 0.18)] as [(CGFloat, CGFloat)] {
            let b = CGPoint(x: c.x + cos(a) * R * at, y: c.y + sin(a) * R * at)
            for s in [-1.0, 1.0] as [CGFloat] {
                ctx.move(to: b); ctx.addLine(to: CGPoint(x: b.x + cos(a + s * .pi / 3) * R * len, y: b.y + sin(a + s * .pi / 3) * R * len))
            }
        }
    }
    ctx.strokePath()
}

ctx.setLineCap(.round); ctx.setLineJoin(.round)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: rgb(0.25, 0.33, 0.48, 0.22))
ctx.beginTransparencyLayer(auxiliaryInfo: nil)
ctx.setStrokeColor(blue); ctx.setLineWidth(40)
// 柱・台・さお
ctx.move(to: CGPoint(x: 512, y: 250)); ctx.addLine(to: CGPoint(x: 512, y: 790))
ctx.move(to: CGPoint(x: 372, y: 230)); ctx.addLine(to: CGPoint(x: 652, y: 230))
ctx.move(to: CGPoint(x: 252, y: 720)); ctx.addLine(to: CGPoint(x: 772, y: 720))
ctx.strokePath()
ctx.setFillColor(blue); ctx.fillEllipse(in: CGRect(x: 476, y: 774, width: 72, height: 72))
for x in [252, 772] as [CGFloat] {
    ctx.setStrokeColor(pale); ctx.setLineWidth(18)
    ctx.move(to: CGPoint(x: x - 125, y: 430)); ctx.addLine(to: CGPoint(x: x, y: 712)); ctx.addLine(to: CGPoint(x: x + 125, y: 430))
    ctx.strokePath()
    ctx.setFillColor(blue)
    ctx.move(to: CGPoint(x: x - 145, y: 432))
    ctx.addQuadCurve(to: CGPoint(x: x + 145, y: 432), control: CGPoint(x: x, y: 270)); ctx.closePath(); ctx.fillPath()
}
ctx.endTransparencyLayer()
ctx.restoreGState()
flake(CGPoint(x: 252, y: 512), 74, 13)
flake(CGPoint(x: 772, y: 512), 74, 13)

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
