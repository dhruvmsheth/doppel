// `Doppel --snapshot <png>` draws the README screenshot: the real panel and icons, filled with demo
// accounts, dropping from a Mac menu bar. Nothing is read from or written to your config.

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

    /// A strip of a Mac screen: the menu bar across the top and Doppel's panel dropping from its icon.
    struct Scene: View {
        let model: Switcher
        let updates: Updater
        let width: CGFloat = 1100, height: CGFloat = 410, bar: CGFloat = 34

        var body: some View {
            ZStack(alignment: .top) {
                wallpaper
                menuBar
            }
            .overlayPreferenceValue(IconBounds.self) { anchor in
                GeometryReader { geo in
                    if let anchor {
                        let icon = geo[anchor]
                        panel.position(x: icon.midX, y: bar + 6 + panelHeight / 2)
                    }
                }
            }
            .frame(width: width, height: height)
            .clipped()
        }

        var panelHeight: CGFloat { 318 }

        var panel: some View {
            MenuPanel(model: model, updates: updates)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color(white: 0.975)))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.black.opacity(0.10), lineWidth: 0.5))
                .shadow(color: .black.opacity(0.22), radius: 22, y: 12)
                .fixedSize()
        }

        var wallpaper: some View {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x3C5A78), Color(hex: 0x5F7F8C), Color(hex: 0x8FA88E)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                // Fine grain hides the banding an 8-bit gradient would show.
                Canvas { ctx, size in
                    var rng = SystemRandomNumberGenerator()
                    for _ in 0..<40000 {
                        let p = CGPoint(x: .random(in: 0..<size.width, using: &rng), y: .random(in: 0..<size.height, using: &rng))
                        ctx.fill(Path(CGRect(origin: p, size: CGSize(width: 0.7, height: 0.7))),
                                 with: .color(Bool.random() ? .white.opacity(0.05) : .black.opacity(0.06)))
                    }
                }
            }
        }

        var menuBar: some View {
            HStack(spacing: 20) {
                Text("Finder").font(.system(size: 13.5, weight: .bold))
                ForEach(["File", "Edit", "View", "Go", "Window", "Help"], id: \.self) { Text($0).font(.system(size: 13.5)) }
                Spacer()
                let live = model.accounts.filter { model.running[$0.id] != nil }
                Image(nsImage: MenuBarStack.image(for: live, model.config))
                    .padding(.horizontal, 8).frame(height: 24)
                    .background(Capsule().fill(.white.opacity(0.25)))
                    .anchorPreference(key: IconBounds.self, value: .bounds) { $0 }
                ForEach(["wifi", "battery.75percent", "magnifyingglass", "switch.2"], id: \.self) {
                    Image(systemName: $0).font(.system(size: 14, weight: .medium))
                }
                Text("Thu Dec 17  9:41 AM").font(.system(size: 13.5, weight: .medium))
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(width: width, height: bar)
            .background(.black.opacity(0.18))
        }
    }

    struct IconBounds: PreferenceKey {
        static var defaultValue: Anchor<CGRect>?
        static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) { value = value ?? nextValue() }
    }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }
}
