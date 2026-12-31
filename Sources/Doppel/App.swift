// Doppel: run several Claude and Codex desktop accounts side by side on one Mac.
//
// A menu-bar app that opens or brings forward the real Claude and ChatGPT (Codex) apps, one
// instance per account, each with its own data folder and environment. Accounts are listed in
// ~/.config/doppel/config.json. Run `Doppel --help` for the command line.

import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

let version = "0.1.0"

let usage = """
Doppel \(version): several Claude and Codex accounts side by side.

Usage: Doppel [command]
  (no command)              run the menu-bar app
  --status                  list accounts and whether each is running
  --list                    print each account as "<id><tab><name>"
  --open <account-id>       open an account, or bring it forward
  --init [options]          write a new config.json
      --claude <names>      comma-separated Claude accounts, such as "Work,Personal"
      --codex <names>       comma-separated Codex accounts
      --icons <style>       off (default), tint or badge
      --force               replace an existing config.json
  --icons <style>           change the Dock icon style of an existing config
  --build-copies            build every account copy now (icons on)
  --remove-copies           move every account copy to the Trash
  --preview-icons <folder>  save each account's icon as a PNG, to try a style
  --check-updates           show installed and downloaded app versions
  --update claude|chatgpt   install a downloaded update, then reopen your accounts
  --rollback claude|chatgpt put the previous version back
  --render-icon <png> <px>  write Doppel's own icon (used by the build)
  --snapshot <png>          draw the README screenshot with demo accounts
  --version
"""

func fail(_ s: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
    exit(code)
}

func value(after flag: String, in args: [String]) -> String? {
    guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
    return args[i + 1]
}

func names(_ s: String?) -> [String] {
    (s ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    static var model: Switcher!
    static var updates: Updater!

    @MainActor func applicationDidFinishLaunching(_ n: Notification) {
        let ev = NSAppleEventManager.shared().currentAppleEvent
        let atLogin = ev?.eventID == kAEOpenApplication
            && ev?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
        if Pin.isOn {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { Pin.show() }
        } else if !atLogin && !CommandLine.arguments.contains("--background") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { AppDelegate.showPanel() }
        }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            var id = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            let n = Int(id.id)
            Task { @MainActor in AppDelegate.model.handleHotkey(n) }
            return noErr
        }, 1, &spec, nil, nil)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening Doppel again (Finder, Spotlight) drops the panel open, since a menu-bar-only app
    /// would otherwise seem to do nothing.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        DispatchQueue.main.async { Pin.isOn ? Pin.show() : AppDelegate.showPanel() }
        return false
    }

    /// Click the menu-bar item, which opens the MenuBarExtra panel.
    static func showPanel() {
        func find(_ v: NSView) -> NSButton? {
            if let b = v as? NSButton { return b }
            for s in v.subviews { if let b = find(s) { return b } }
            return nil
        }
        for w in NSApp.windows where w.className.contains("NSStatusBarWindow") {
            if let c = w.contentView, let b = find(c) { b.performClick(nil); return }
        }
    }
}

@main
struct DoppelApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model: Switcher
    @StateObject private var updates: Updater

    init() {
        // Apps opened through macOS inherit Doppel's own environment, and removing a key from the
        // launch environment doesn't unset it. So if Doppel was started from a shell that had one
        // account's CLAUDE_CONFIG_DIR or CODEX_HOME, drop it here, or every account would get it.
        for k in AppKind.allCases.map(\.homeVariable) { unsetenv(k) }
        let args = Array(CommandLine.arguments.dropFirst())
        if let cmd = args.first, cmd.hasPrefix("--"), cmd != "--background" {
            MainActor.assumeIsolated { Self.command(cmd, args) }
            RunLoop.main.run()   // commands that wait (open, update) exit when done
        }
        let m = Switcher()
        AppDelegate.model = m
        _model = StateObject(wrappedValue: m)
        let u = Updater(model: m)
        AppDelegate.updates = u
        _updates = StateObject(wrappedValue: u)
    }

    var body: some Scene {
        MenuBarExtra {
            MenuPanel(model: model, updates: updates)
        } label: {
            MenuBarLabel(model: model)
        }
        .menuBarExtraStyle(.window)
    }

    // MARK: command line

    @MainActor static func command(_ cmd: String, _ args: [String]) {
        switch cmd {
        case "--help", "-h":
            print(usage); exit(0)

        case "--version":
            print(version); exit(0)

        case "--render-icon":
            guard args.count >= 3, let px = Int(args[2]) else { fail("usage: --render-icon <png> <px>", code: 2) }
            AppIcon.writePNG(size: px, to: args[1]); exit(0)

        case "--snapshot":
            guard let out = args.dropFirst().first else { fail("usage: --snapshot <png>", code: 2) }
            Snapshot.render(to: out); exit(0)

        case "--status":
            let s = Switcher(hotkeys: false)
            if let e = s.lastError { fail(e) }
            for a in s.accounts {
                let state = (s.running[a.id].map { "running (pid \($0))" } ?? "closed") + (s.stale.contains(a.id) ? ", older version: restart to update" : "") + (s.wrongFolder.contains(a.id) ? ", WRONG agent folder: restart it" : "")
                let key = a.hotkey.map { "⌃⌥\($0)" } ?? "  "
                print("\(key)  \(a.id.padding(toLength: 20, withPad: " ", startingAt: 0)) \(a.dockName.padding(toLength: 22, withPad: " ", startingAt: 0)) \(state)")
            }
            for k in s.skydives {
                let state = s.skydiveRunning == k.id ? "running" : "closed"
                print("⌃⌥0  \("skydive".padding(toLength: 20, withPad: " ", startingAt: 0)) \("Skydive (\(k.account.name))".padding(toLength: 22, withPad: " ", startingAt: 0)) \(state)")
            }
            exit(0)

        case "--list":
            for a in ConfigStore.load().accounts { print("\(a.id)\t\(a.dockName)") }
            exit(0)

        case "--init":
            if FileManager.default.fileExists(atPath: Paths.configFile.path) && !args.contains("--force") {
                fail("\(Paths.configFile.path) already exists. Add --force to replace it.")
            }
            let claude = names(value(after: "--claude", in: args)), codex = names(value(after: "--codex", in: args))
            if claude.isEmpty && codex.isEmpty { fail("give at least one of --claude or --codex", code: 2) }
            for (k, list) in [(AppKind.claude, claude), (.codex, codex)] where !list.isEmpty && !k.isInstalled {
                print("note: \(k.defaultPath) is not installed yet; its accounts will open once it is.")
            }
            var style = IconStyle.off
            if let s = value(after: "--icons", in: args) {
                guard let v = IconStyle(rawValue: s) else { fail("--icons must be off, tint or badge", code: 2) }
                style = v
            }
            ConfigStore.save(Config(icons: style, accounts: ConfigStore.make(claude: claude, codex: codex)))
            print("wrote \(Paths.configFile.path)")
            exit(0)

        case "--icons":
            guard let s = args.dropFirst().first, let style = IconStyle(rawValue: s) else { fail("usage: --icons off|tint|badge", code: 2) }
            var c = ConfigStore.load()
            c.icons = style
            ConfigStore.save(c)
            if style == .off { Copies.removeAll() }
            print("Dock icons: \(style.title.lowercased())")
            exit(0)

        case "--open":
            guard let id = args.dropFirst().first else { fail("usage: --open <account-id>", code: 2) }
            let s = Switcher(hotkeys: false)
            guard let a = s.accounts.first(where: { $0.id == id }) else {
                fail("no account \"\(id)\". Accounts: \(s.accounts.map(\.id).joined(separator: ", "))")
            }
            s.open(a)
            Task { @MainActor in
                let end = Date().addingTimeInterval(300)
                while !s.building.isEmpty, Date() < end { try? await Task.sleep(for: .milliseconds(300)) }
                let wait = Date().addingTimeInterval(20)
                while !s.pendingFocus.isEmpty, Date() < wait { try? await Task.sleep(for: .milliseconds(300)) }
                if let e = s.lastError { fail(e) }
                exit(0)
            }

        case "--build-copies":
            let c = ConfigStore.load()
            guard c.icons != .off else { fail("Dock icons are off. Turn them on with --icons tint (or badge).") }
            var bad = false
            for a in c.accounts where Copies.wanted(a, style: c.icons) {
                do { print("\(a.id): \(try Copies.ensure(a, c).path)") }
                catch { print("\(a.id): \(error.localizedDescription)"); bad = true }
            }
            exit(bad ? 1 : 0)

        case "--preview-icons":
            guard let dir = args.dropFirst().first else { fail("usage: --preview-icons <folder>", code: 2) }
            let c = ConfigStore.load()
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            for a in c.accounts {
                guard let k = a.appKind else { continue }
                var art = NSWorkspace.shared.icon(forFile: expand(a.app))
                if k == .codex, let codex = Icons.codexArt(a.app) { art = codex }
                let rep = c.icons == .off ? nil : Icons.render(a, c, kind: k, art: art, size: 512)
                let png = rep?.representation(using: .png, properties: [:])
                    ?? NSBitmapImageRep(data: art.tiffRepresentation ?? Data())?.representation(using: .png, properties: [:])
                let out = (dir as NSString).appendingPathComponent("\(a.id).png")
                try? png?.write(to: URL(fileURLWithPath: out))
                print(out)
            }
            exit(0)

        case "--remove-copies":
            Copies.removeAll(); print("moved account copies to the Trash"); exit(0)

        case "--check-updates", "--update", "--rollback":
            let s = Switcher(hotkeys: false)
            let u = Updater(model: s)
            if cmd == "--check-updates" {
                for t in AppTarget.all {
                    let x = u.info[t.id] ?? UpdateInfo()
                    print("\(t.name): \(x.installed)  downloaded: \(x.staged ?? "-")  rollback: \(x.rollback ?? "-")")
                }
                exit(0)
            }
            guard let t = AppTarget.all.first(where: { $0.id == args.dropFirst().first }) else {
                fail("usage: \(cmd) claude|chatgpt", code: 2)
            }
            Task { @MainActor in
                if cmd == "--update" { await u.update(t) } else { await u.rollback(t) }
                try? await Task.sleep(for: .seconds(8))   // let the reopened accounts settle
                exit(0)
            }

        default:
            fail("unknown command \(cmd)\n\n\(usage)", code: 2)
        }
    }
}
