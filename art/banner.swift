// Draws the README banner: swift art/banner.swift docs/banner.png
// Everything is drawn here (no app artwork), so the banner can be regenerated and restyled freely.

import AppKit

let W: CGFloat = 1280, H: CGFloat = 640, scale: CGFloat = 2
let out = CommandLine.arguments.dropFirst().first ?? "docs/banner.png"

func hex(_ h: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
let ink = hex(0x1D1B18), muted = hex(0x6F6A62), faint = hex(0xA39D93)
let navy = (hex(0x34506B), hex(0x1A2C40)), sage = (hex(0x93B087), hex(0x5A7650))
let blue = hex(0x2383E2), green = hex(0x34C759)

func font(_ size: CGFloat, _ weight: NSFont.Weight, rounded: Bool = false) -> NSFont {
    let f = NSFont.systemFont(ofSize: size, weight: weight)
    guard rounded, let d = f.fontDescriptor.withDesign(.rounded) else { return f }
    return NSFont(descriptor: d, size: size) ?? f
}

@discardableResult
func text(_ s: String, _ f: NSFont, _ c: NSColor, at p: NSPoint, kern: CGFloat = 0) -> NSSize {
    let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: c, .kern: kern])
    a.draw(at: p)
    return a.size()
}

func shadow(_ blur: CGFloat, _ y: CGFloat, _ alpha: CGFloat, _ body: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let s = NSShadow()
    s.shadowBlurRadius = blur; s.shadowOffset = NSSize(width: 0, height: -y)
    s.shadowColor = NSColor.black.withAlphaComponent(alpha)
    s.set()
    body()
    NSGraphicsContext.restoreGraphicsState()
}

/// A Dock-style tile: kind gradient with a neutral glyph (never an app maker's logo).
func tile(_ r: NSRect, personal: Bool, symbol: String) {
    let path = NSBezierPath(roundedRect: r, xRadius: r.width * 0.225, yRadius: r.width * 0.225)
    let (top, bottom) = personal ? sage : navy
    shadow(r.width * 0.08, r.width * 0.03, 0.18) { top.setFill(); path.fill() }
    NSGradient(colors: [top, bottom])!.draw(in: path, angle: -80)
    let cfg = NSImage.SymbolConfiguration(pointSize: r.width * 0.42, weight: .semibold)
        .applying(.init(paletteColors: [hex(personal ? 0xFBF6EC : 0xF4E9DC)]))
    if let g = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        let z = g.size
        g.draw(in: NSRect(x: r.midX - z.width / 2, y: r.midY - z.height / 2, width: z.width, height: z.height))
    }
}

/// Doppel's mark: an outlined circle behind a solid one, with a blue dot.
func mark(_ r: NSRect) {
    let body = NSBezierPath(roundedRect: r, xRadius: r.width * 0.225, yRadius: r.width * 0.225)
    shadow(r.width * 0.06, r.width * 0.025, 0.16) { NSColor.white.setFill(); body.fill() }
    hex(0x000000, 0.07).setStroke(); body.lineWidth = 1; body.stroke()
    let w = r.width, c = NSPoint(x: r.midX, y: r.midY)
    let rad = w * 0.19, lw = w * 0.055
    let left = NSPoint(x: c.x - w * 0.085, y: c.y + w * 0.01), right = NSPoint(x: c.x + w * 0.095, y: c.y - w * 0.01)
    let gap = rad + w * 0.04
    NSGraphicsContext.saveGraphicsState()
    let clip = NSBezierPath(rect: r)
    clip.appendOval(in: NSRect(x: right.x - gap, y: right.y - gap, width: 2 * gap, height: 2 * gap))
    clip.windingRule = .evenOdd; clip.addClip()
    let ring = NSBezierPath(ovalIn: NSRect(x: left.x - rad, y: left.y - rad, width: 2 * rad, height: 2 * rad))
    ring.lineWidth = lw; ink.setStroke(); ring.stroke()
    NSGraphicsContext.restoreGraphicsState()
    ink.setFill(); NSBezierPath(ovalIn: NSRect(x: right.x - rad, y: right.y - rad, width: 2 * rad, height: 2 * rad)).fill()
    let dr = w * 0.042
    blue.setFill(); NSBezierPath(ovalIn: NSRect(x: right.x + rad * 0.3 - dr, y: right.y + rad * 0.3 - dr, width: 2 * dr, height: 2 * dr)).fill()
}

func pill(_ s: String, at p: NSPoint, symbol: String) -> CGFloat {
    let f = font(17, .medium)
    let label = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: ink])
    let z = label.size()
    let w = z.width + 58, h: CGFloat = 38
    let r = NSRect(x: p.x, y: p.y, width: w, height: h)
    let path = NSBezierPath(roundedRect: r, xRadius: h / 2, yRadius: h / 2)
    hex(0xFFFFFF, 0.75).setFill(); path.fill()
    hex(0x000000, 0.08).setStroke(); path.lineWidth = 1; path.stroke()
    let cfg = NSImage.SymbolConfiguration(pointSize: 15, weight: .semibold).applying(.init(paletteColors: [muted]))
    if let g = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        g.draw(in: NSRect(x: r.minX + 16, y: r.midY - g.size.height / 2, width: g.size.width, height: g.size.height))
    }
    label.draw(at: NSPoint(x: r.minX + 40, y: r.midY - z.height / 2))
    return w
}

func row(y: CGFloat, x: CGFloat, width: CGFloat, name: String, app: String, detail: String, personal: Bool,
         symbol: String, live: String?, key: String, current: Bool = false) {
    if current {
        hex(0x000000, 0.045).setFill()
        NSBezierPath(roundedRect: NSRect(x: x - 10, y: y - 10, width: width + 20, height: 66), xRadius: 12, yRadius: 12).fill()
    }
    let t = NSRect(x: x, y: y, width: 46, height: 46)
    tile(t, personal: personal, symbol: symbol)
    if live != nil {
        NSColor.white.setFill(); NSBezierPath(ovalIn: NSRect(x: t.maxX - 12, y: t.minY - 3, width: 15, height: 15)).fill()
        green.setFill(); NSBezierPath(ovalIn: NSRect(x: t.maxX - 10, y: t.minY - 1, width: 11, height: 11)).fill()
    }
    let n = text(name, font(18, .semibold), ink, at: NSPoint(x: x + 62, y: y + 22))
    let a = text(app, font(18, .regular), faint, at: NSPoint(x: x + 68 + n.width, y: y + 22))
    if current {
        let cx = x + 80 + n.width + a.width
        let r = NSRect(x: cx, y: y + 25, width: 62, height: 19)
        hex(0x000000, 0.07).setFill(); NSBezierPath(roundedRect: r, xRadius: 9.5, yRadius: 9.5).fill()
        text("Current", font(11.5, .semibold), muted, at: NSPoint(x: cx + 9, y: y + 27))
    }
    text(detail, font(14.5, .regular), muted, at: NSPoint(x: x + 62, y: y + 1))
    let right = live ?? key
    let f = live == nil ? font(15, .medium, rounded: true) : NSFont.monospacedDigitSystemFont(ofSize: 15.5, weight: .medium)
    let z = NSAttributedString(string: right, attributes: [.font: f]).size()
    text(right, f, live == nil ? faint : muted, at: NSPoint(x: x + width - z.width, y: y + 14))
}

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * scale), pixelsHigh: Int(H * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: W, height: H)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high

// Paper background with a faint dot grid and two soft colour fields (work navy, personal sage).
let all = NSRect(x: 0, y: 0, width: W, height: H)
NSGradient(colors: [hex(0xFAF8F4), hex(0xF1ECE3)])!.draw(in: all, angle: -90)
NSGradient(colors: [hex(0x34506B, 0.16), hex(0x34506B, 0)])!.draw(fromCenter: NSPoint(x: 1010, y: 520), radius: 0,
    toCenter: NSPoint(x: 1010, y: 520), radius: 420, options: [])
NSGradient(colors: [hex(0x93B087, 0.22), hex(0x93B087, 0)])!.draw(fromCenter: NSPoint(x: 1140, y: 90), radius: 0,
    toCenter: NSPoint(x: 1140, y: 90), radius: 380, options: [])
hex(0x000000, 0.055).setFill()
for gx in stride(from: CGFloat(20), to: W, by: 28) {
    for gy in stride(from: CGFloat(20), to: H, by: 28) { NSBezierPath(ovalIn: NSRect(x: gx, y: gy, width: 2, height: 2)).fill() }
}

// Left: name, tagline, what it does.
let left: CGFloat = 96
mark(NSRect(x: left, y: 426, width: 92, height: 92))
text("Doppel", font(92, .bold, rounded: true), ink, at: NSPoint(x: left - 4, y: 290), kern: -2)
text("Every Claude and Codex account,", font(31, .medium), muted, at: NSPoint(x: left, y: 236))
text("side by side on one Mac.", font(31, .medium), muted, at: NSPoint(x: left, y: 196))
var px = left
for (s, sym) in [("Menu bar", "menubar.rectangle"), ("Hotkeys", "command"), ("Own Dock icons", "dock.rectangle")] {
    px += pill(s, at: NSPoint(x: px, y: 118), symbol: sym) + 12
}
px = left
for (s, sym) in [("Separate sign-ins", "person.2.fill"), ("Safe updates", "arrow.triangle.2.circlepath")] {
    px += pill(s, at: NSPoint(x: px, y: 68), symbol: sym) + 12
}

// Right: the panel, as it looks in the menu bar.
let card = NSRect(x: 712, y: 88, width: 476, height: 466)
shadow(40, 18, 0.16) {
    NSColor.white.setFill()
    NSBezierPath(roundedRect: card, xRadius: 22, yRadius: 22).fill()
}
hex(0x000000, 0.06).setStroke()
let edge = NSBezierPath(roundedRect: card, xRadius: 22, yRadius: 22); edge.lineWidth = 1; edge.stroke()

var tx = card.minX + 20
for (i, t) in ["All", "Claude", "Codex"].enumerated() {
    let f = font(16, .medium)
    let z = NSAttributedString(string: t, attributes: [.font: f]).size()
    let r = NSRect(x: tx, y: card.maxY - 58, width: z.width + 30, height: 34)
    if i == 0 { hex(0x000000, 0.08).setFill(); NSBezierPath(roundedRect: r, xRadius: 17, yRadius: 17).fill() }
    text(t, f, i == 0 ? ink : muted, at: NSPoint(x: r.minX + 15, y: r.midY - z.height / 2))
    tx += r.width + 4
}
for (i, sym) in ["ellipsis", "pin.fill"].enumerated() {
    let r = NSRect(x: card.maxX - 54 - CGFloat(i) * 42, y: card.maxY - 58, width: 34, height: 34)
    hex(0x000000, 0.06).setFill(); NSBezierPath(ovalIn: r).fill()
    let cfg = NSImage.SymbolConfiguration(pointSize: 14, weight: .semibold).applying(.init(paletteColors: [i == 1 ? blue : ink]))
    if let g = NSImage(systemSymbolName: sym, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
        g.draw(in: NSRect(x: r.midX - g.size.width / 2, y: r.midY - g.size.height / 2, width: g.size.width, height: g.size.height))
    }
}

let rx = card.minX + 28, rw = card.width - 56
row(y: card.maxY - 136, x: rx, width: rw, name: "Work", app: "Claude", detail: "work@example.com",
    personal: false, symbol: "bubble.left.and.bubble.right.fill", live: "3h 12m", key: "⌃⌥1", current: true)
row(y: card.maxY - 212, x: rx, width: rw, name: "Personal", app: "Claude", detail: "me@example.com",
    personal: true, symbol: "bubble.left.and.bubble.right.fill", live: "48m", key: "⌃⌥2")
row(y: card.maxY - 288, x: rx, width: rw, name: "Work", app: "Codex", detail: "Team workspace",
    personal: false, symbol: "terminal.fill", live: "1h 05m", key: "⌃⌥3")
row(y: card.maxY - 364, x: rx, width: rw, name: "Personal", app: "Codex", detail: "API key",
    personal: true, symbol: "terminal.fill", live: nil, key: "⌃⌥4")

hex(0x000000, 0.07).setFill()
NSBezierPath(rect: NSRect(x: card.minX + 24, y: card.minY + 66, width: card.width - 48, height: 1)).fill()
text("Claude", font(15, .medium), ink, at: NSPoint(x: rx, y: card.minY + 30))
text("19.2 → 19.3", NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), blue, at: NSPoint(x: rx + 62, y: card.minY + 31))
let upd = NSRect(x: card.maxX - 28 - 76, y: card.minY + 26, width: 76, height: 28)
blue.setFill(); NSBezierPath(roundedRect: upd, xRadius: 14, yRadius: 14).fill()
text("Update", font(13.5, .semibold), .white, at: NSPoint(x: upd.minX + 15, y: upd.minY + 5))

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
