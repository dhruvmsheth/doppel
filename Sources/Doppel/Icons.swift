// Account icons. Doppel ships no app artwork: every icon is drawn on your Mac from the app you
// have installed, then restyled for the account.
//
//  - tint:  the tile is recoloured by account kind (work navy, personal sage) and the mark goes
//           pale, so you can tell work from personal at a glance in the Dock and app switcher.
//  - badge: the app's own icon with a small work (briefcase) or personal (person) pill in the
//           corner, numbered when there are two accounts of one kind.
// Art stays inside the icon's squircle: macOS 26 puts icons whose art spills past it on a grey plate.

import AppKit

enum Icons {
    /// The Codex art the ChatGPT app shows once it is running (its bundle icon is the ChatGPT logo).
    static func codexArt(_ app: String) -> NSImage? {
        NSImage(contentsOfFile: expand(app) + "/Contents/Resources/icon-codex-light.png")
    }

    /// The icon for one account, as the panel and Dock show it.
    static func image(_ a: Account, _ c: Config, size: CGFloat) -> NSImage {
        let kind = a.appKind
        var art = NSWorkspace.shared.icon(forFile: expand(a.app))
        if kind == .codex, let codex = codexArt(a.app) { art = codex }
        guard let kind, Copies.wanted(a, style: c.icons) else { return art }
        let img = NSImage(size: NSSize(width: size, height: size))
        img.addRepresentation(render(a, c, kind: kind, art: art, size: size))
        return img
    }

    static func render(_ a: Account, _ c: Config, kind: AppKind, art: NSImage, size s: CGFloat) -> NSBitmapImageRep {
        let px = Int(s)
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        art.draw(in: NSRect(x: 0, y: 0, width: s, height: s))
        if c.icons == .badge { drawBadge(a, size: s) }
        NSGraphicsContext.restoreGraphicsState()
        if c.icons == .tint { Tint.apply(rep, kind: kind, colors: Tint.colors(a, c)) }
        return rep
    }

    static func writeICNS(_ a: Account, _ c: Config, kind: AppKind, art: NSImage, to out: URL, scratch: URL) throws {
        let set = scratch.appendingPathComponent("icon.iconset")
        try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
        for b in [16, 32, 128, 256, 512] {
            for (scale, suffix) in [(1, ""), (2, "@2x")] {
                let rep = render(a, c, kind: kind, art: art, size: CGFloat(b * scale))
                guard let png = rep.representation(using: .png, properties: [:]) else { continue }
                try png.write(to: set.appendingPathComponent("icon_\(b)x\(b)\(suffix).png"))
            }
        }
        let (code, out) = run("/usr/bin/iconutil", ["-c", "icns", set.path, "-o", out.path])
        try? FileManager.default.removeItem(at: set)
        if code != 0 { throw CopyError.failed("iconutil: \(out)") }
    }

    // MARK: badge style

    static let workBlue = NSColor(hex: 0x0A84FF), personalPurple = NSColor(hex: 0xBF5AF2)

    static func drawBadge(_ a: Account, size s: CGFloat) {
        let color = a.isPersonal ? personalPurple : workBlue
        let h = s * 0.27, ring = s * 0.018
        let cfg = NSImage.SymbolConfiguration(pointSize: h * 0.50, weight: .bold).applying(.init(paletteColors: [.white]))
        guard let glyph = NSImage(systemSymbolName: a.isPersonal ? "person.fill" : "briefcase.fill",
                                  accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else { return }
        let gz = glyph.size
        let num = a.number.map {
            NSAttributedString(string: "\($0)", attributes: [.font: NSFont.systemFont(ofSize: h * 0.58, weight: .heavy),
                                                            .foregroundColor: NSColor.white])
        }
        let w = num.map { h * 0.26 + gz.width + h * 0.12 + $0.size().width + h * 0.26 } ?? h
        let r = NSRect(x: s * 0.86 - w, y: s * 0.86 - h, width: w, height: h)
        NSGraphicsContext.saveGraphicsState()
        let sh = NSShadow()
        sh.shadowColor = NSColor.black.withAlphaComponent(0.28)
        sh.shadowBlurRadius = s * 0.02
        sh.shadowOffset = NSSize(width: 0, height: -s * 0.008)
        sh.set()
        NSColor.white.setFill()
        NSBezierPath(roundedRect: r.insetBy(dx: -ring, dy: -ring), xRadius: h / 2 + ring, yRadius: h / 2 + ring).fill()
        NSGraphicsContext.restoreGraphicsState()
        color.setFill()
        NSBezierPath(roundedRect: r, xRadius: h / 2, yRadius: h / 2).fill()
        let gx = num == nil ? r.midX - gz.width / 2 : r.minX + h * 0.26
        glyph.draw(in: NSRect(x: gx, y: r.midY - gz.height / 2, width: gz.width, height: gz.height))
        if let num {
            let z = num.size()
            num.draw(at: NSPoint(x: r.maxX - h * 0.26 - z.width, y: r.midY - z.height / 2))
        }
    }
}

/// Recolours an app icon's tile in place (premultiplied RGBA from NSBitmapImageRep).
enum Tint {
    struct RGB { var r, g, b: Double }

    static func hex(_ h: UInt32) -> RGB { RGB(r: Double((h >> 16) & 255) / 255, g: Double((h >> 8) & 255) / 255, b: Double(h & 255) / 255) }
    static func hex(_ s: String) -> RGB? { UInt32(s.trimmingCharacters(in: CharacterSet(charactersIn: "# ")), radix: 16).map(hex) }
    static func mix(_ a: RGB, _ b: RGB, _ t: Double) -> RGB { RGB(r: a.r + (b.r - a.r) * t, g: a.g + (b.g - a.g) * t, b: a.b + (b.b - a.b) * t) }

    static let work = (hex(0x34506B), hex(0x1A2C40))       // navy
    static let personal = (hex(0x93B087), hex(0x5A7650))   // sage
    static let cream = hex(0xF4E9DC), creamLight = hex(0xFBF6EC)

    struct Colors { var top: RGB; var bottom: RGB; var mark: RGB; var personal: Bool }

    /// The account's tile gradient: config.json "colors" if set, else navy or sage.
    static func colors(_ a: Account, _ c: Config) -> Colors {
        let fallback = a.isPersonal ? personal : work
        let custom = (c.colors?[a.resolvedKind.rawValue] ?? []).compactMap(hex)
        let top = custom.first ?? fallback.0, bottom = custom.count > 1 ? custom[1] : (custom.first ?? fallback.1)
        return Colors(top: top, bottom: bottom, mark: a.isPersonal ? creamLight : cream, personal: a.isPersonal)
    }

    static func apply(_ rep: NSBitmapImageRep, kind: AppKind, colors c: Colors) {
        guard let p = rep.bitmapData, rep.samplesPerPixel == 4, rep.bitsPerSample == 8 else { return }
        let w = rep.pixelsWide, h = rep.pixelsHigh, row = rep.bytesPerRow
        // y counts from the top row of the bitmap, so the gradient runs light at the top.
        func bg(_ x: Int, _ y: Int) -> RGB { mix(c.top, c.bottom, (Double(y) + Double(x) * 0.25) / (Double(h) * 1.25)) }
        func put(_ i: Int, _ v: RGB, _ a: Double) {
            p[i] = UInt8(max(0, min(1, v.r)) * a * 255)
            p[i + 1] = UInt8(max(0, min(1, v.g)) * a * 255)
            p[i + 2] = UInt8(max(0, min(1, v.b)) * a * 255)
        }
        if kind == .claude {
            // A white mark on a coloured tile: how white a pixel is says how much of it is mark.
            for y in 0..<h { for x in 0..<w {
                let i = y * row + x * 4; let a = Double(p[i + 3]) / 255; if a == 0 { continue }
                let b = Double(p[i + 2]) / 255 / a
                put(i, mix(bg(x, y), c.mark, max(0, min(1, (b - 0.36) / 0.64))), a)
            }}
            return
        }
        // Codex: the mark is the saturated region plus the holes inside it; everything reachable
        // from the corner without crossing the mark is tile.
        var mark = [Bool](repeating: false, count: w * h)
        for y in 0..<h { for x in 0..<w {
            let i = y * row + x * 4; if p[i + 3] < 10 { continue }
            let r = Double(p[i]), g = Double(p[i + 1]), b = Double(p[i + 2]); let mx = max(r, g, b), mn = min(r, g, b)
            mark[y * w + x] = mx > 0 && (mx - mn) / mx > 0.22
        }}
        var outside = [Bool](repeating: false, count: w * h); var stack = [0]; outside[0] = true
        while let k = stack.popLast() {
            let x = k % w, y = k / w
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let nx = x + dx, ny = y + dy
                guard nx >= 0, ny >= 0, nx < w, ny < h else { continue }
                let n = ny * w + nx
                if !outside[n] && !mark[n] { outside[n] = true; stack.append(n) }
            }
        }
        let satScale = c.personal ? 0.12 : 0.25, lift = c.personal ? 0.15 : 0.10
        for y in 0..<h { for x in 0..<w {
            let i = y * row + x * 4; let a = Double(p[i + 3]) / 255; if a == 0 { continue }
            let r = Double(p[i]) / 255 / a, g = Double(p[i + 1]) / 255 / a, b = Double(p[i + 2]) / 255 / a
            if outside[y * w + x] {
                let f = 0.9 + 0.1 * ((r + g + b) / 3) / 0.96   // keep the tile's own shading
                let t = bg(x, y); put(i, RGB(r: t.r * f, g: t.g * f, b: t.b * f), a)
            } else {
                // Mostly desaturated and lifted, so the mark reads pale on the tile.
                var hu: CGFloat = 0, sa: CGFloat = 0, br: CGFloat = 0, al: CGFloat = 0
                NSColor(deviceRed: r, green: g, blue: b, alpha: 1).getHue(&hu, saturation: &sa, brightness: &br, alpha: &al)
                let n = NSColor(deviceHue: hu, saturation: sa * satScale, brightness: min(1, br + lift), alpha: 1)
                put(i, RGB(r: n.redComponent, g: n.greenComponent, b: n.blueComponent), a)
            }
        }}
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

/// Doppel's own icon: two overlapping circles (two accounts, one in front) on a white tile.
enum AppIcon {
    static let ink = NSColor(hex: 0x191919), accent = NSColor(hex: 0x2383E2)

    static func image(size s: CGFloat = 512) -> NSImage {
        NSImage(size: NSSize(width: s, height: s), flipped: false) { _ in
            let inset = s * 100 / 1024
            let body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
            let tile = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)
            NSGraphicsContext.saveGraphicsState()
            let sh = NSShadow()
            sh.shadowColor = NSColor.black.withAlphaComponent(0.18)
            sh.shadowBlurRadius = s * 0.022
            sh.shadowOffset = NSSize(width: 0, height: -s * 0.010)
            sh.set()
            NSColor.white.setFill(); tile.fill()
            NSGraphicsContext.restoreGraphicsState()
            NSGradient(colors: [NSColor(hex: 0xFFFFFF), NSColor(hex: 0xF4F4F2)])!.draw(in: tile, angle: -90)
            NSColor.black.withAlphaComponent(0.08).setStroke()
            let edge = NSBezierPath(roundedRect: body.insetBy(dx: s * 0.002, dy: s * 0.002),
                                    xRadius: body.width * 0.223, yRadius: body.width * 0.223)
            edge.lineWidth = s * 0.004; edge.stroke()

            let w = body.width, c = NSPoint(x: body.midX, y: body.midY)
            let r = w * 0.19, lw = w * 0.055
            let left = NSPoint(x: c.x - w * 0.085, y: c.y + w * 0.01)
            let right = NSPoint(x: c.x + w * 0.095, y: c.y - w * 0.01)
            // Outlined circle behind, knocked out where the solid one sits.
            let gap = r + w * 0.04
            NSGraphicsContext.saveGraphicsState()
            let clip = NSBezierPath(rect: body)
            clip.appendOval(in: NSRect(x: right.x - gap, y: right.y - gap, width: 2 * gap, height: 2 * gap))
            clip.windingRule = .evenOdd
            clip.addClip()
            let ring = NSBezierPath(ovalIn: NSRect(x: left.x - r, y: left.y - r, width: 2 * r, height: 2 * r))
            ring.lineWidth = lw
            ink.setStroke(); ring.stroke()
            NSGraphicsContext.restoreGraphicsState()
            ink.setFill()
            NSBezierPath(ovalIn: NSRect(x: right.x - r, y: right.y - r, width: 2 * r, height: 2 * r)).fill()
            let dr = w * 0.042
            accent.setFill()
            NSBezierPath(ovalIn: NSRect(x: right.x + r * 0.30 - dr, y: right.y + r * 0.30 - dr, width: 2 * dr, height: 2 * dr)).fill()
            return true
        }
    }

    static func writePNG(size px: Int, to path: String) {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image(size: CGFloat(px)).draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
