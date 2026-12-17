// `Doppel --snapshot <png>` draws the README screenshot: the real panel and icons, filled with demo
// accounts, under a menu bar and above a Dock. Nothing is read from or written to your config.

import AppKit
import SwiftUI

@MainActor
enum Snapshot {
    static let accounts = [
        Account(id: "claude-work", name: "Work", app: AppKind.claude.defaultPath, kind: .work, detail: "you@company.com", hotkey: 1),
        Account(id: "claude-personal", name: "Personal", app: AppKind.claude.defaultPath, kind: .personal, detail: "you@example.com", hotkey: 2),
        Account(id: "codex-work", name: "Work", app: AppKind.codex.defaultPath, kind: .work, detail: "Team workspace", hotkey: 3),
        Account(id: "codex-personal", name: "Personal", app: AppKind.codex.defaultPath, kind: .personal, detail: "API key", hotkey: 4),
    ]

    static func render(to path: String) {
        let model = Switcher(hotkeys: false)
        model.frozen = true
        model.config = Config(icons: .tint, accounts: accounts)
        let now = Date()
        model.running = ["claude-work": 1, "claude-personal": 2, "codex-work": 3]
        model.demoStarts = ["claude-work": now - 3 * 3600 - 12 * 60, "claude-personal": now - 48 * 60,
                            "codex-work": now - 65 * 60]
        model.front = "claude-work"
        model.axTrusted = true
        model.lastError = nil
        let updates = Updater(model: model)
        updates.message = nil

        let renderer = ImageRenderer(content: Scene(model: model, updates: updates).environment(\.colorScheme, .light))
        renderer.scale = 2
        guard let cg = renderer.cgImage else { fail("could not render the snapshot") }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        print("wrote \(path)")
    }

    struct Scene: View {
        let model: Switcher
        let updates: Updater
        let size = CGSize(width: 880, height: 570)

        var body: some View {
            ZStack(alignment: .top) {
                wallpaper
                VStack(spacing: 0) {
                    menuBar
                    HStack(alignment: .top) {
                        MenuPanel(model: model, updates: updates)
                            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color(white: 0.965)))
                            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(.black.opacity(0.08)))
                            .shadow(color: .black.opacity(0.25), radius: 18, y: 10)
                            .padding(.top, 7)
                    }
                    Spacer()
                    dock.padding(.bottom, 14)
                }
            }
            .frame(width: size.width, height: size.height)
        }

        var wallpaper: some View {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x1C2738), Color(hex: 0x2E4152), Color(hex: 0x4D6656)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Color(hex: 0x93B087).opacity(0.45), .clear], center: .init(x: 0.15, y: 0.9),
                               startRadius: 0, endRadius: 520)
                RadialGradient(colors: [Color(hex: 0x6E8FB5).opacity(0.35), .clear], center: .init(x: 0.85, y: 0.05),
                               startRadius: 0, endRadius: 480)
                // Fine grain hides the banding an 8-bit gradient would show.
                Canvas { ctx, size in
                    var rng = SystemRandomNumberGenerator()
                    for _ in 0..<60000 {
                        let p = CGPoint(x: .random(in: 0..<size.width, using: &rng), y: .random(in: 0..<size.height, using: &rng))
                        ctx.fill(Path(CGRect(origin: p, size: CGSize(width: 0.7, height: 0.7))),
                                 with: .color(Bool.random() ? .white.opacity(0.06) : .black.opacity(0.08)))
                    }
                }
            }
        }

        var menuBar: some View {
            HStack(spacing: 18) {
                Text("Finder").font(.system(size: 13.5, weight: .bold))
                Text("File").font(.system(size: 13.5))
                Text("Edit").font(.system(size: 13.5))
                Text("View").font(.system(size: 13.5))
                Spacer()
                Image(systemName: "wifi").font(.system(size: 14, weight: .semibold))
                Image(systemName: "battery.75percent").font(.system(size: 15))
                Image(systemName: "magnifyingglass").font(.system(size: 13.5, weight: .semibold))
                Text("Thu 9:41").font(.system(size: 13.5, weight: .medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 16)
            .frame(height: 32)
            .overlay {
                let live = model.accounts.filter { model.running[$0.id] != nil }
                Image(nsImage: MenuBarStack.image(for: live, model.config))
                    .padding(.horizontal, 9).padding(.vertical, 3)
                    .background(Capsule().fill(.white.opacity(0.22)))
            }
            .background(.black.opacity(0.28))
        }

        var dock: some View {
            HStack(spacing: 12) {
                ForEach(model.accounts) { a in
                    VStack(spacing: 5) {
                        Image(nsImage: Avatar.icon(a, model.config)).resizable().frame(width: 62, height: 62)
                        Circle().fill(.white.opacity(model.running[a.id] != nil ? 0.85 : 0)).frame(width: 4.5, height: 4.5)
                    }
                }
            }
            .padding(.horizontal, 14).padding(.top, 10).padding(.bottom, 5)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.16)))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(.white.opacity(0.22)))
        }
    }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }
}
