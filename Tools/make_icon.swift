// Renders the F75 Studio app icon to a 1024x1024 PNG.
// Usage: swift Tools/make_icon.swift <out.png>
import AppKit

let S: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon_1024.png"
let cs = CGColorSpace(name: CGColorSpace.displayP3)!
let ctx = CGContext(data: nil, width: Int(S), height: Int(S), bitsPerComponent: 8, bytesPerRow: 0,
                    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func c(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: cs, components: [CGFloat((hex >> 16) & 255) / 255, CGFloat((hex >> 8) & 255) / 255, CGFloat(hex & 255) / 255, a])!
}
func grad(_ cols: [CGColor], _ locs: [CGFloat]? = nil) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: cols as CFArray, locations: locs)!
}
func rr(_ r: CGRect, _ rad: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil) }

// macOS icon grid: 824pt body inside 1024 canvas.
let body = CGRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = rr(body, 185)

// Drop shadow
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: c(0x000000, 0.45))
ctx.addPath(bodyPath); ctx.setFillColor(c(0x000000)); ctx.fillPath()
ctx.restoreGState()

// Body gradient
ctx.saveGState()
ctx.addPath(bodyPath); ctx.clip()
ctx.drawLinearGradient(grad([c(0x050506), c(0x000000)]), start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
// RGB glow pooled under the keycap
let stops: [(CGFloat, CGFloat, CGFloat)] = [(0.13, 0.83, 0.93), (0.55, 0.36, 0.96), (0.96, 0.45, 0.71)]
func mix(_ t: CGFloat) -> CGColor {
    let u = t * 2, i = min(Int(u), 1), f = u - CGFloat(i)
    let a = stops[i], b = stops[i + 1]
    return CGColor(colorSpace: cs, components: [a.0 + (b.0 - a.0) * f, a.1 + (b.1 - a.1) * f, a.2 + (b.2 - a.2) * f, 0.42])!
}
ctx.saveGState()
ctx.setBlendMode(.screen)
for i in 0..<13 {
    let t = CGFloat(i) / 12
    let col = mix(t)
    let p = CGPoint(x: 300 + t * 424, y: 290)
    ctx.drawRadialGradient(grad([col, col.copy(alpha: 0)!]), startCenter: p, startRadius: 0, endCenter: p, endRadius: 230, options: [])
}
ctx.restoreGState()
// Top sheen
ctx.drawLinearGradient(grad([c(0xFFFFFF, 0.04), c(0xFFFFFF, 0)]), start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 760), options: [])
ctx.restoreGState()
// Hairline rim
ctx.addPath(rr(body.insetBy(dx: 1.5, dy: 1.5), 184)); ctx.setStrokeColor(c(0xFFFFFF, 0.14)); ctx.setLineWidth(3); ctx.strokePath()

// Keycap: skirt
let skirt = CGRect(x: 262, y: 268, width: 500, height: 480)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -26), blur: 50, color: c(0x000000, 0.6))
ctx.addPath(rr(skirt, 92)); ctx.setFillColor(c(0x2A2E3A)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(rr(skirt, 92)); ctx.clip()
ctx.drawLinearGradient(grad([c(0x3A3F4E), c(0x1A1D26)]), start: CGPoint(x: 512, y: 748), end: CGPoint(x: 512, y: 268), options: [])
// RGB underglow on the bottom edge of the skirt
ctx.setBlendMode(.screen)
ctx.drawLinearGradient(grad([c(0x22D3EE, 0.85), c(0x8B5CF6, 0.85), c(0xF472B6, 0.85)]), start: CGPoint(x: 262, y: 0), end: CGPoint(x: 762, y: 0), options: [])
ctx.restoreGState()
// Re-cover the skirt except a thin glowing lip at the bottom
ctx.saveGState()
ctx.addPath(rr(CGRect(x: 262, y: 282, width: 500, height: 466), 90)); ctx.clip()
ctx.drawLinearGradient(grad([c(0x3A3F4E), c(0x1A1D26)]), start: CGPoint(x: 512, y: 748), end: CGPoint(x: 512, y: 282), options: [])
ctx.restoreGState()

// Keycap: dished top surface
let top = CGRect(x: 312, y: 352, width: 400, height: 366)
ctx.saveGState()
ctx.addPath(rr(top, 64)); ctx.clip()
ctx.drawLinearGradient(grad([c(0x4A5062), c(0x2B2F3B)]), start: CGPoint(x: 512, y: 718), end: CGPoint(x: 512, y: 352), options: [])
ctx.drawRadialGradient(grad([c(0x000000, 0.18), c(0x000000, 0)]), startCenter: CGPoint(x: 512, y: 520), startRadius: 0,
                       endCenter: CGPoint(x: 512, y: 520), endRadius: 260, options: [])
ctx.restoreGState()
ctx.addPath(rr(top.insetBy(dx: 1, dy: 1), 63)); ctx.setStrokeColor(c(0xFFFFFF, 0.14)); ctx.setLineWidth(2); ctx.strokePath()

// Legend: "F75" with a soft RGB gradient fill
let font = NSFont.systemFont(ofSize: 148, weight: .bold)
let rounded = font.fontDescriptor.withDesign(.rounded).flatMap { NSFont(descriptor: $0, size: 148) } ?? font
let attr = NSAttributedString(string: "F75", attributes: [.font: rounded, .kern: -2])
let line = CTLineCreateWithAttributedString(attr)
let b = CTLineGetImageBounds(line, ctx)
let origin = CGPoint(x: 512 - b.width / 2 - b.minX, y: 535 - b.height / 2 - b.minY)
ctx.saveGState()
ctx.textPosition = origin
ctx.setTextDrawingMode(.clip)
CTLineDraw(line, ctx)
ctx.drawLinearGradient(grad([c(0x67E8F9), c(0xA78BFA), c(0xF9A8D4)]), start: CGPoint(x: origin.x, y: 600), end: CGPoint(x: origin.x + b.width, y: 470), options: [])
ctx.restoreGState()

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote", out)
