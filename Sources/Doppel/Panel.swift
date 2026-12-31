// The menu bar: a small stack of the running accounts' icons (the one in front first), and a
// panel that lists every account with its live state, plus app updates. The panel can be pinned
// so it stays open as a floating window.

import AppKit
import ApplicationServices
import ServiceManagement
import SwiftUI

enum Avatar {
    /// Icons are rendered by recolouring every pixel, so they are cached per account and style.
    private static var cache: [String: NSImage] = [:]

    static func reset() { cache = [:] }

    static func icon(_ a: Account, _ c: Config) -> NSImage {
        let key = "\(a.id)|\(c.icons.rawValue)|\(a.name)|\(a.resolvedKind.rawValue)"
        if let i = cache[key] { return i }
        let img = Icons.image(a, c, size: 128)
        cache[key] = img
        return img
    }

    /// App icons carry ~10% transparent margin; scale up a little so the tile fills the rect.
    static func draw(_ a: Account, _ c: Config, in r: NSRect) {
        let g = r.width * 0.09
        icon(a, c).draw(in: r.insetBy(dx: -g, dy: -g))
    }

    static func image(_ a: Account, _ c: Config, size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in draw(a, c, in: rect); return true }
    }
}

enum MenuBarStack {
    static func image(for list: [Account], _ c: Config) -> NSImage {
        let d: CGFloat = 17, step: CGFloat = 11, gap: CGFloat = 1.4, h: CGFloat = 18
        guard !list.isEmpty else {
            // Nothing running: Doppel's mark as a template image, so it follows the menu bar's colour.
            let img = NSImage(size: NSSize(width: d, height: h), flipped: false) { _ in
                let r = NSRect(x: 1.5, y: 1.5, width: d - 3, height: d - 3)
                let ring = NSBezierPath(ovalIn: r); ring.lineWidth = 1.6
                NSColor.black.setStroke(); ring.stroke()
                NSBezierPath(ovalIn: r.insetBy(dx: 4.2, dy: 4.2)).fill()
                return true
            }
            img.isTemplate = true
            return img
        }
        let w = d + step * CGFloat(list.count - 1)
        return NSImage(size: NSSize(width: w, height: h), flipped: false) { _ in
            // Right to left, so the first (frontmost) account sits on top; each cuts a thin gap into
            // the one under it.
            for (i, a) in list.enumerated().reversed() {
                let r = NSRect(x: CGFloat(i) * step, y: (h - d) / 2, width: d, height: d)
                if let ctx = NSGraphicsContext.current {
                    ctx.saveGraphicsState()
                    ctx.compositingOperation = .destinationOut
                    let cut = r.insetBy(dx: -gap, dy: -gap)
                    NSBezierPath(roundedRect: cut, xRadius: cut.width * 0.27, yRadius: cut.width * 0.27).fill()
                    ctx.restoreGraphicsState()
                }
                Avatar.draw(a, c, in: r)
            }
            return true
        }
    }
}

struct MenuBarLabel: View {
    @ObservedObject var model: Switcher
    var body: some View {
        let live = model.accounts.filter { model.running[$0.id] != nil }
        let ordered = live.sorted { ($0.id == model.front ? 0 : 1) < ($1.id == model.front ? 0 : 1) }
        Image(nsImage: MenuBarStack.image(for: ordered, model.config))
    }
}

// MARK: - Panel

struct MenuPanel: View {
    @ObservedObject var model: Switcher
    @ObservedObject var updates: Updater
    var pinned = false
    @State private var tab = "All"
    @Environment(\.dismiss) private var dismiss
    @State private var loginItem = SMAppService.mainApp.status == .enabled

    var tabs: [String] {
        let kinds = Set(model.accounts.compactMap(\.appKind))
        return kinds.count > 1 ? ["All"] + AppKind.allCases.filter(kinds.contains).map(\.label) : []
    }

    var shown: [Account] {
        let ordered = AppKind.allCases.flatMap { k in model.accounts.filter { $0.appKind == k } }
            + model.accounts.filter { $0.appKind == nil }
        return tab == "All" ? ordered : ordered.filter { $0.appLabel == tab }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 2) {
                ForEach(tabs, id: \.self) { t in
                    Button { withAnimation(.easeOut(duration: 0.15)) { tab = t } } label: {
                        Text(t).font(.system(size: 13, weight: .medium))
                            .padding(.horizontal, 12).padding(.vertical, 5)
                            .foregroundStyle(tab == t ? .primary : .secondary)
                            .background(Capsule().fill(Color.primary.opacity(tab == t ? 0.10 : 0)))
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
                if tabs.isEmpty { Text("Doppel").font(.system(size: 13, weight: .semibold)).padding(.leading, 8) }
                Spacer()
                CircleButton(symbol: pinned ? "pin.fill" : "pin", tint: pinned ? Brand.blue : nil) {
                    pinned ? Pin.unpin() : Pin.pin()
                }
                .help(pinned ? "Unpin: close the panel" : "Pin: keep this panel open")
                settingsMenu
            }
            .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 6)

            VStack(spacing: 0) {
                ForEach(shown) { a in
                    PanelRow(account: a, config: model.config, pid: model.running[a.id], started: model.started(a.id),
                             isFront: model.front == a.id,
                             launching: model.launching.contains(a.id) || model.building.contains(a.id),
                             stale: model.stale.contains(a.id), wrongFolder: model.wrongFolder.contains(a.id),
                             open: { if !pinned { dismiss() }; model.open(a) }, quit: { model.quit(a) },
                             restart: { model.restart(a) })
                }
                if !model.skydives.isEmpty && (tab == "All" || tab == AppKind.codex.label) {
                    SkydiveRow(installs: model.skydives, running: model.skydiveRunning,
                               open: { s in if !pinned { dismiss() }; model.openSkydive(s) },
                               quit: { Skydive.quit(model.skydives) })
                }
                if model.accounts.isEmpty {
                    Text("No accounts yet. Run ./setup.sh, or choose Edit accounts… below.")
                        .font(.system(size: 12)).foregroundStyle(.secondary).padding(14)
                }
            }
            .padding(.horizontal, 6)
            .animation(.easeOut(duration: 0.18), value: tab)

            if !model.axTrusted {
                HStack(spacing: 8) {
                    Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
                    Text("Allow Accessibility so switching is instant and reliable.")
                        .font(.system(size: 11.5)).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    PillButton(title: "Allow", prominent: true) { model.requestAccessibility() }
                }
                .padding(.horizontal, 14).padding(.top, 6)
            }
            if let e = model.lastError {
                Text(e).font(.system(size: 11)).foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 14).padding(.top, 4)
            }

            if !AppTarget.all.isEmpty {
                Divider().padding(.horizontal, 14).padding(.vertical, 6)
                PanelUpdates(updates: updates).padding(.horizontal, 6).padding(.bottom, 8)
            } else {
                Spacer().frame(height: 8)
            }
        }
        .frame(width: 330)
        .onAppear {
            // While pinned, a click on the menu-bar icon just brings the pinned panel forward.
            if !pinned && Pin.isOn { dismiss(); Pin.show(); return }
            model.refresh(); model.axTrusted = AXIsProcessTrusted(); updates.check()
        }
    }

    var settingsMenu: some View {
        Menu {
            Toggle("Open at login", isOn: $loginItem)
            Picker("Dock icons", selection: Binding(get: { model.config.icons }, set: { model.setIcons($0) })) {
                ForEach(IconStyle.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Divider()
            Button("Edit accounts…") { NSWorkspace.shared.open(Paths.configFile) }
            Button("Reload accounts") { model.reload() }
            Button("Show logs") { NSWorkspace.shared.open(Paths.logs) }
            Divider()
            Button("Quit Doppel") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: "ellipsis").font(.system(size: 12, weight: .semibold))
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(0.07)))
                .contentShape(Circle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .onChange(of: loginItem) { _, on in
            do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() }
            catch { model.lastError = "Open at login: \(error.localizedDescription)" }
        }
    }
}

enum Brand {
    static let blue = Color(nsColor: NSColor(hex: 0x2383E2))
    static let live = Color(nsColor: NSColor(hex: 0x34C759))
}

struct PanelRow: View {
    let account: Account
    let config: Config
    let pid: pid_t?
    let started: Date?
    let isFront: Bool
    let launching: Bool
    var stale = false
    var wrongFolder = false
    let open: () -> Void
    let quit: () -> Void
    var restart: () -> Void = {}
    @State private var hover = false

    var body: some View {
        Button(action: open) { content }
            .buttonStyle(RowStyle(hover: hover, isFront: isFront))
            .onHover { h in withAnimation(.easeOut(duration: 0.1)) { hover = h } }
            .contextMenu {
                Button(pid == nil ? "Open" : "Switch to", action: open)
                if pid != nil { Button("Quit", action: quit) }
                if stale { Button("Restart to update", action: restart) }
            }
            .opacity(pid == nil && !launching ? 0.75 : 1)
            .animation(.easeOut(duration: 0.2), value: pid)
            .help(account.hotkey.map { "⌃⌥\($0)" } ?? "")
            .accessibilityLabel(account.dockName)
    }

    var content: some View {
        HStack(spacing: 11) {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: Avatar.image(account, config, size: 64)).resizable().frame(width: 34, height: 34)
                if pid != nil {
                    Circle().fill(Brand.live).frame(width: 9, height: 9)
                        .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.8))
                        .offset(x: 1, y: 1)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    Text(account.name).font(.system(size: 13.5, weight: .semibold))
                    Text(account.appLabel).font(.system(size: 13.5)).foregroundStyle(.tertiary)
                    if isFront {
                        Text("Current").font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Color.primary.opacity(0.08)))
                            .foregroundStyle(.secondary)
                    }
                }
                if wrongFolder {
                    Text("Using another account's chat folder").font(.system(size: 11.5)).foregroundStyle(.red).lineLimit(1)
                } else if let d = account.detail {
                    Text(d).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            trailing
        }
        .padding(.horizontal, 8).padding(.vertical, 7)
        .contentShape(Rectangle())
    }

    @ViewBuilder var trailing: some View {
        if launching {
            ProgressView().controlSize(.small)
        } else if wrongFolder, pid != nil {
            PillButton(title: "Fix", prominent: true, action: restart)
                .help("\(account.dockName) was started with another account's Claude Code or Codex folder, so its chats may look missing. Restart it to fix.")
        } else if stale, pid != nil {
            PillButton(title: "Restart", prominent: true, action: restart)
                .help("\(account.dockName) is still running an older version. Restart it to use the new one.")
        } else if hover, pid != nil {
            Button(action: quit) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.primary.opacity(0.08)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Quit \(account.dockName)")
        } else if pid != nil, let start = started {
            TimelineView(.periodic(from: .now, by: 30)) { tl in
                Text(uptime(from: start, to: tl.date)).font(.system(size: 12, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
            }
        } else if hover {
            Text("Open").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
        } else if let n = account.hotkey {
            Text("⌃⌥\(n)").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.tertiary)
        }
    }

    func uptime(from a: Date, to b: Date) -> String {
        let m = max(0, Int(b.timeIntervalSince(a) / 60))
        if m < 60 { return "\(m)m" }
        let h = m / 60
        return h < 24 ? "\(h)h \(m % 60)m" : "\(h / 24)d \(h % 24)h"
    }
}

/// One row for Skydive. With more than one Codex account that has it, a small switch picks whose.
struct SkydiveRow: View {
    let installs: [SkydiveInstall]
    let running: String?
    let open: (SkydiveInstall?) -> Void
    let quit: () -> Void
    @State private var hover = false

    var current: SkydiveInstall? {
        installs.first { $0.id == running } ?? Skydive.preferred(installs)
    }

    var body: some View {
        Button { open(current) } label: {
            HStack(spacing: 11) {
                ZStack(alignment: .bottomTrailing) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: installs[0].url.path)).resizable().frame(width: 34, height: 34)
                    if running != nil {
                        Circle().fill(Brand.live).frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.8))
                            .offset(x: 1, y: 1)
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text("Skydive").font(.system(size: 13.5, weight: .semibold))
                        if let c = current { Text(c.account.name).font(.system(size: 13.5)).foregroundStyle(.tertiary) }
                    }
                    Text(running == nil ? "Voice and screen helper" : "Running")
                        .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength: 6)
                if installs.count > 1 {
                    HStack(spacing: 2) {
                        ForEach(installs) { s in
                            Button { open(s) } label: {
                                Text(s.account.name).font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .foregroundStyle(s.id == current?.id ? .primary : .secondary)
                                    .background(Capsule().fill(Color.primary.opacity(s.id == current?.id ? 0.10 : 0)))
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("Open \(s.account.name)'s Skydive")
                        }
                    }
                } else if hover, running != nil {
                    Button(action: quit) {
                        Image(systemName: "xmark").font(.system(size: 10, weight: .bold))
                            .frame(width: 22, height: 22)
                            .background(Circle().fill(Color.primary.opacity(0.08)))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help("Quit Skydive")
                } else {
                    Text("⌃⌥0").font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .contentShape(Rectangle())
        }
        .buttonStyle(RowStyle(hover: hover, isFront: false))
        .onHover { h in withAnimation(.easeOut(duration: 0.1)) { hover = h } }
        .contextMenu {
            ForEach(installs) { s in Button("Open \(s.account.name)'s Skydive") { open(s) } }
            if running != nil { Button("Quit Skydive", action: quit) }
        }
        .opacity(running == nil ? 0.75 : 1)
        .help("⌃⌥0")
    }
}

struct PanelUpdates: View {
    @ObservedObject var updates: Updater
    /// The app whose Check just found nothing new, so its button can say so for a moment.
    @State private var upToDate: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(AppTarget.all) { t in row(t) }
            if let m = updates.message {
                Text(m).font(.system(size: 11)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 8).padding(.top, 2)
            }
        }
    }

    func row(_ t: AppTarget) -> some View {
        let i = updates.info[t.id] ?? UpdateInfo()
        return HStack(spacing: 9) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: t.path)).resizable().frame(width: 18, height: 18)
            Text(t.name).font(.system(size: 12.5, weight: .medium)).fixedSize()
            Text(i.staged.map { "\(i.installed) → \($0)" } ?? i.installed)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(i.staged == nil ? AnyShapeStyle(.tertiary) : AnyShapeStyle(Brand.blue))
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 4)
            if updates.busy == t.id {
                ProgressView().controlSize(.small)
            } else if i.staged != nil {
                PillButton(title: "Update", prominent: true) { Task { await updates.update(t) } }
            } else if upToDate == t.id {
                Label("Up to date", systemImage: "checkmark").font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary).padding(.horizontal, 6)
                    .transition(.opacity)
            } else {
                PillButton(title: "Check") {
                    updates.check()
                    if updates.info[t.id]?.staged == nil {
                        updates.say("\(t.name) \(i.installed) is the newest version on this Mac. \(t.name) downloads updates by itself while it runs.")
                        withAnimation { upToDate = t.id }
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { withAnimation { if upToDate == t.id { upToDate = nil } } }
                    }
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .contextMenu {
            if let r = i.rollback { Button("Roll back to \(r)") { Task { await updates.rollback(t) } } }
            Button("Show rollback copies") { NSWorkspace.shared.open(Updater.rollbackDir) }
        }
        .disabled(updates.busy != nil && updates.busy != t.id)
    }
}

struct CircleButton: View {
    let symbol: String
    var tint: Color?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint ?? .primary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(Color.primary.opacity(0.07)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }
}

struct PillButton: View {
    let title: String
    var prominent = false
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 11.5, weight: .medium)).fixedSize()
                .padding(.horizontal, 10).padding(.vertical, 3.5)
                .foregroundStyle(prominent ? Color.white : Color.primary)
                .background(Capsule().fill(prominent ? Brand.blue : Color.primary.opacity(hover ? 0.14 : 0.08)))
                .brightness(prominent && hover ? -0.06 : 0)
                .contentShape(Capsule())
                .onHover { hover = $0 }
        }
        .buttonStyle(.plain)
    }
}

struct RowStyle: ButtonStyle {
    let hover: Bool
    let isFront: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(configuration.isPressed ? 0.14 : hover ? 0.08 : isFront ? 0.045 : 0)))
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.08), value: configuration.isPressed)
    }
}

// MARK: - Pinned panel

/// "Keep open": the same panel in a floating window that never takes focus from the app you switch
/// to, and stays up until unpinned. The pinned state and position are remembered.
final class PinnedPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
enum Pin {
    static var panel: PinnedPanel?
    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: "panelPinned") }
        set { UserDefaults.standard.set(newValue, forKey: "panelPinned") }
    }

    static func pin() {
        isOn = true
        // Close the drop-down so only the pinned copy remains.
        for w in NSApp.windows where w.isVisible && !(w is PinnedPanel) && !w.className.contains("StatusBar") { w.orderOut(nil) }
        show()
    }

    static func unpin() { isOn = false; panel?.orderOut(nil) }

    static func show() {
        guard let model = AppDelegate.model, let updates = AppDelegate.updates else { return }
        if panel == nil {
            let p = PinnedPanel(contentRect: NSRect(x: 0, y: 0, width: 330, height: 400),
                                styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isFloatingPanel = true
            p.level = .floating
            p.hidesOnDeactivate = false
            p.isMovableByWindowBackground = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            let host = NSHostingView(rootView: MenuPanel(model: model, updates: updates, pinned: true)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)))
            host.sizingOptions = [.preferredContentSize]
            p.contentView = host
            host.layoutSubtreeIfNeeded()
            p.setContentSize(host.fittingSize)
            place(p)
            // Remember where it was dragged (top-left only; the height follows the content).
            if let o = UserDefaults.standard.string(forKey: "pinnedOrigin") { p.setFrameTopLeftPoint(NSPointFromString(o)) }
            NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: p, queue: .main) { _ in
                MainActor.assumeIsolated {
                    UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: p.frame.minX, y: p.frame.maxY)), forKey: "pinnedOrigin")
                }
            }
            panel = p
        }
        panel?.orderFrontRegardless()
    }

    /// Just under the menu-bar icon.
    static func place(_ p: NSPanel) {
        let item = NSApp.windows.first { $0.className.contains("NSStatusBarWindow") }?.frame
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let w = p.frame.width, h = p.frame.height
        var x = item.map { $0.midX - w / 2 } ?? screen.maxX - w - 10
        x = min(max(x, screen.minX + 8), screen.maxX - w - 8)
        p.setFrameOrigin(NSPoint(x: x, y: screen.maxY - h - 6))
    }
}
