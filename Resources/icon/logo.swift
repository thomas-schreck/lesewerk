import AppKit
import CoreGraphics

// Renders the lesewerk app icon: hexwerk's dark tile and teal→blue gradient,
// with a page and a Markdown "#" instead of the hexagon and "0x" (chosen
// 2026-12-16 over a page with lines of text). Usage: logo <size> <out.png> —
// `make icon` builds Resources/AppIcon.icns from it.
let args = CommandLine.arguments
let size = CGFloat(Double(args[1])!), out = args[2]

let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(
    data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
    space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
let s = size / 1024
// macOS icon grid: 824×824 rounded rect centered in 1024.
let tile = CGRect(x: 100 * s, y: 100 * s, width: 824 * s, height: 824 * s)
let tilePath = CGPath(roundedRect: tile, cornerWidth: 185 * s, cornerHeight: 185 * s, transform: nil)
// Small sizes get heavier lines, or the details vanish.
let small = size <= 64

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255,
        alpha: a)
}
func gradient(_ a: UInt32, _ b: UInt32) -> CGGradient {
    CGGradient(colorsSpace: cs, colors: [color(a), color(b)] as CFArray, locations: [0, 1])!
}
func fillWithGradient(_ path: CGPath) {
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(
        gradient(0x5EEAD4, 0x3B82F6), start: CGPoint(x: tile.minX, y: tile.maxY), end: CGPoint(x: tile.maxX, y: tile.minY),
        options: [])
    ctx.restoreGState()
}

// Soft drop shadow under the tile, like system icons.
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10 * s), blur: 28 * s, color: color(0x000000, 0.35))
ctx.addPath(tilePath)
ctx.setFillColor(color(0x101218))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(tilePath)
ctx.clip()
ctx.drawLinearGradient(
    gradient(0x1E2230, 0x0B0D13), start: CGPoint(x: 0, y: tile.maxY), end: CGPoint(x: 0, y: tile.minY), options: [])
ctx.restoreGState()

// The page: portrait, top right corner folded.
let page = CGRect(x: 312 * s, y: 236 * s, width: 400 * s, height: 532 * s)
let fold: CGFloat = 120 * s
let outline = CGMutablePath()
outline.move(to: CGPoint(x: page.minX, y: page.minY))
outline.addLine(to: CGPoint(x: page.maxX, y: page.minY))
outline.addLine(to: CGPoint(x: page.maxX, y: page.maxY - fold))
outline.addLine(to: CGPoint(x: page.maxX - fold, y: page.maxY))
outline.addLine(to: CGPoint(x: page.minX, y: page.maxY))
outline.closeSubpath()
outline.move(to: CGPoint(x: page.maxX - fold, y: page.maxY))
outline.addLine(to: CGPoint(x: page.maxX - fold, y: page.maxY - fold))
outline.addLine(to: CGPoint(x: page.maxX, y: page.maxY - fold))
let stroke = outline.copy(
    strokingWithWidth: (small ? 64 : 40) * s, lineCap: .round, lineJoin: .round, miterLimit: 10)
fillWithGradient(stroke)

let inner = CGPoint(x: page.midX, y: page.minY + (page.height - fold) / 2)
let fs = (small ? 300 : 260) * s
let font = NSFont.monospacedSystemFont(ofSize: fs, weight: small ? .heavy : .semibold)
let hash = CTLineCreateWithAttributedString(
    NSAttributedString(string: "#", attributes: [.font: font, .foregroundColor: NSColor.white]))
let bounds = CTLineGetBoundsWithOptions(hash, .useGlyphPathBounds)
ctx.textPosition = CGPoint(x: inner.x - bounds.midX, y: inner.y - bounds.midY)
CTLineDraw(hash, ctx)

let img = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: img)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
