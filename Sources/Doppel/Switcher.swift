// The switcher: finds which accounts are running, opens an account or brings it forward, and
// owns the control-option-<n> hotkeys.

import AppKit
import ApplicationServices
import Carbon.HIToolbox

// MARK: - Process inspection

/// Full argv of a process, read with sysctl(KERN_PROCARGS2). Works for the same user only.
func processArguments(_ pid: pid_t) -> [String] { processArgsAndEnv(pid).0 }

/// The process's environment, which KERN_PROCARGS2 lists right after argv.
func processEnvironment(_ pid: pid_t) -> [String: String] {
    var env: [String: String] = [:]
    for kv in processArgsAndEnv(pid).1 {
        guard let eq = kv.firstIndex(of: "=") else { continue }
        env[String(kv[..<eq])] = String(kv[kv.index(after: eq)...])
    }
    return env
}

private func processArgsAndEnv(_ pid: pid_t) -> ([String], [String]) {
    var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
    var size = 0
    guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 0 else { return ([], []) }
    var buf = [UInt8](repeating: 0, count: size)
    guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > MemoryLayout<Int32>.size else { return ([], []) }
    let argc = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
    var i = MemoryLayout<Int32>.size
    while i < size && buf[i] != 0 { i += 1 }   // executable path
    while i < size && buf[i] == 0 { i += 1 }   // padding
    var args: [String] = []
    var env: [String] = []
    var start = i
    while i < size {
        if buf[i] == 0 {
            if i == start { break }   // an empty string ends the environment
            let s = String(decoding: buf[start..<i], as: UTF8.self)
            if args.count < argc { args.append(s) } else { env.append(s) }
            start = i + 1
        }
        i += 1
    }
    return (args, env)
}

func userDataDirArg(_ args: [String]) -> String? {
    args.first { $0.hasPrefix("--user-data-dir=") }.map { expand(String($0.dropFirst("--user-data-dir=".count))) }
}

// MARK: - Model

@MainActor
final class Switcher: ObservableObject {
    @Published var config: Config = ConfigStore.load()
    @Published var running: [String: pid_t] = [:]
    @Published var launching: Set<String> = []
    @Published var building: Set<String> = []
    @Published var lastError: String? = ConfigStore.lastError
    /// The account whose window is in front (nil when some other app is).
    @Published var front: String?
    @Published var axTrusted = AXIsProcessTrusted()
    /// Codex accounts that have Skydive, and which one's Skydive is running ("?" = unknown copy).
    @Published var skydives: [SkydiveInstall] = []
    @Published var skydiveRunning: String?
    /// Running accounts still on an older version than the app installed now (restart to update).
    @Published var stale: Set<String> = []
    /// Running accounts whose CLAUDE_CONFIG_DIR / CODEX_HOME isn't the one in the config, so their
    /// agent reads another account's chats. Shown with a Restart button.
    @Published var wrongFolder: Set<String> = []
    /// Freshly launched accounts still waiting for their first window to be brought forward.
    var pendingFocus: Set<String> = []
    /// Start times shown instead of the real ones (only for the README screenshot).
    var demoStarts: [String: Date] = [:]
    /// Keeps demo state from being replaced by the real running apps (README screenshot only).
    var frozen = false
    private var hotkeys: [EventHotKeyRef?] = []

    var accounts: [Account] { config.accounts }

    init(hotkeys: Bool = true) {
        refresh()
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.refresh() }
            }
        }
        nc.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] n in
            let pid = (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
            Task { @MainActor in
                guard let self else { return }
                if let id = self.running.first(where: { $0.value == pid })?.key { self.front = id }
                else if pid != getpid() { self.front = nil }
            }
        }
        if hotkeys { registerHotkeys() }
    }

    func reload() {
        config = ConfigStore.load()
        lastError = ConfigStore.lastError
        registerHotkeys()
        refresh()
    }

    func setIcons(_ style: IconStyle) {
        config.icons = style
        ConfigStore.save(config)
        Avatar.reset()
    }

    /// Match running app instances to accounts by app bundle (plain or copy) and data folder.
    func refresh() {
        guard !frozen else { return }
        var map: [String: pid_t] = [:]
        for app in NSWorkspace.shared.runningApplications {
            guard let url = app.bundleURL?.standardizedFileURL.path else { continue }
            let dataDir = userDataDirArg(processArguments(app.processIdentifier))
            for a in accounts where URL(fileURLWithPath: expand(a.app)).standardizedFileURL.path == url
                || Copies.url(a).standardizedFileURL.path == url {
                if a.userDataDir.map(expand) == dataDir { map[a.id] = app.processIdentifier }
            }
        }
        running = map
        launching.subtract(map.keys)
        stale = Set(map.compactMap { id, pid in
            guard let a = accounts.first(where: { $0.id == id }),
                  let started = NSRunningApplication(processIdentifier: pid)?.launchDate else { return nil }
            if Copies.wanted(a, style: config.icons) { return Copies.isCurrent(a, config) ? nil : id }
            let plist = expand(a.app) + "/Contents/Info.plist"
            let changed = (try? FileManager.default.attributesOfItem(atPath: plist)[.modificationDate]) as? Date
            return changed.map { $0 > started } == true ? id : nil
        })
        wrongFolder = Set(map.compactMap { id, pid in
            guard let a = accounts.first(where: { $0.id == id }) else { return nil }
            let env = processEnvironment(pid)
            guard !env.isEmpty else { return nil }
            let off = AppKind.allCases.map(\.homeVariable).contains { a.env?[$0].map(expand) != env[$0] }
            return off ? id : nil
        })
        if !wrongFolder.isEmpty { Log.write("wrong agent folder: \(wrongFolder.sorted().joined(separator: ", "))") }
        skydives = Skydive.installs(accounts)
        skydiveRunning = Skydive.running(skydives).map { $0.1?.id ?? "?" }
        if let fp = NSWorkspace.shared.frontmostApplication?.processIdentifier, fp != getpid() {
            front = map.first(where: { $0.value == fp })?.key
        }
    }

    /// Bring the account forward if it is running, otherwise start it.
    func open(_ a: Account) {
        refresh()
        if let pid = running[a.id], let app = NSRunningApplication(processIdentifier: pid) {
            focus(app)
            return
        }
        if Copies.wanted(a, style: config.icons) { openCopy(a) } else { openPlain(a) }
    }

    /// Start the account's own signed copy of the app (its own Dock tile), building the copy first
    /// if the app changed. If that fails, open the plain app so the account still works.
    private func openCopy(_ a: Account) {
        let cfg = config
        if Copies.isCurrent(a, cfg) { launch(a, at: Copies.url(a)); return }
        guard !building.contains(a.id) else { return }
        building.insert(a.id)
        Task.detached {
            let result = Result { try Copies.ensure(a, cfg) }
            await MainActor.run {
                self.building.remove(a.id)
                switch result {
                case .success(let url): self.launch(a, at: url)
                case .failure(let e):
                    self.lastError = "\(a.dockName): couldn't build its Dock copy (\(e.localizedDescription)). Opened the plain app."
                    Log.write("copy \(a.id) failed: \(e.localizedDescription)")
                    self.openPlain(a)
                }
            }
        }
    }

    private func openPlain(_ a: Account) { launch(a, at: URL(fileURLWithPath: expand(a.app))) }

    private func launch(_ a: Account, at appURL: URL) {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.createsNewApplicationInstance = true   // never hand off to another account's instance
        cfg.activates = true
        if let d = a.userDataDir {
            let path = expand(d)
            try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
            cfg.arguments = ["--user-data-dir=\(path)"]
        }
        cfg.environment = environment(for: a)
        for k in AppKind.allCases.map(\.homeVariable) {
            if let dir = a.env?[k] { try? FileManager.default.createDirectory(atPath: expand(dir), withIntermediateDirectories: true) }
        }
        launching.insert(a.id)
        lastError = nil
        Log.write("open \(a.id) via \(appURL.lastPathComponent)")
        NSWorkspace.shared.openApplication(at: appURL, configuration: cfg) { app, err in
            Task { @MainActor in
                if let err {
                    Log.write("open \(a.id) failed: \(err.localizedDescription)")
                    self.lastError = "\(a.dockName): \(err.localizedDescription)"
                    self.launching.remove(a.id)
                }
                self.refresh()
                if let app { self.pendingFocus.insert(a.id); self.bringForwardWhenReady(app, id: a.id) }
            }
        }
    }

    /// Doppel's own environment plus the account's variables. A per-account variable that leaked
    /// in from the shell that started Doppel is dropped, so it can't send one account's agent to
    /// another account's folder.
    func environment(for a: Account) -> [String: String] {
        var e = ProcessInfo.processInfo.environment
        for k in AppKind.allCases.map(\.homeVariable) { e.removeValue(forKey: k) }
        for (k, v) in a.env ?? [:] { e[k] = expand(v) }
        return e
    }

    /// A menu-bar app can't keep a freshly launched app in front: when the panel closes, macOS
    /// hands focus back to the previous app and the new window opens behind it. Wait for the first
    /// window (Electron takes a few seconds), then bring it forward the same way a switch does.
    private func bringForwardWhenReady(_ app: NSRunningApplication, id: String, tries: Int = 0) {
        if app.isTerminated { pendingFocus.remove(id); Log.write("open \(id) exited during launch"); return }
        if hasVisibleWindow(app.processIdentifier) || tries >= 60 {
            pendingFocus.remove(id)
            focus(app)
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            self?.bringForwardWhenReady(app, id: id, tries: tries + 1)
        }
    }

    /// Bring one specific instance to the front. With Accessibility allowed, set it frontmost and
    /// raise its main window, which works whatever app is active. Without it, fall back to plain
    /// activation, which macOS sometimes ignores.
    func focus(_ app: NSRunningApplication) {
        let el = AXUIElementCreateApplication(app.processIdentifier)
        let ok = AXIsProcessTrusted()
            && AXUIElementSetAttributeValue(el, kAXFrontmostAttribute as CFString, kCFBooleanTrue) == .success
        if ok {
            var v: AnyObject?
            AXUIElementCopyAttributeValue(el, kAXWindowsAttribute as CFString, &v)
            let wins = (v as? [AXUIElement]) ?? []
            func minimized(_ w: AXUIElement) -> Bool {
                var m: AnyObject?
                AXUIElementCopyAttributeValue(w, kAXMinimizedAttribute as CFString, &m)
                return (m as? Bool) ?? false
            }
            if wins.isEmpty || wins.allSatisfy(minimized) {
                // The window was closed (Electron keeps running) or minimized: a Dock-click style
                // "reopen" makes the app show it again.
                for w in wins { AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse) }
                if wins.isEmpty { reopen(app.processIdentifier) }
            } else {
                var win: AnyObject?
                if AXUIElementCopyAttributeValue(el, kAXMainWindowAttribute as CFString, &win) == .success, let w = win {
                    AXUIElementPerformAction(w as! AXUIElement, kAXRaiseAction as CFString)
                }
            }
        } else {
            if !hasVisibleWindow(app.processIdentifier) { reopen(app.processIdentifier) }
            NSApplication.shared.activate()
            NSApplication.shared.yieldActivation(to: app)
            if !app.activate(from: NSRunningApplication.current, options: [.activateAllWindows]) {
                _ = app.activate(options: [.activateAllWindows])
            }
            axTrusted = AXIsProcessTrusted()
        }
        front = accounts.first { running[$0.id] == app.processIdentifier }?.id
    }

    /// Ask macOS for Accessibility: shows its prompt and opens the settings pane.
    func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        axTrusted = AXIsProcessTrustedWithOptions(opts)
        if !axTrusted {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
    }

    /// Whether the process has a normal window on screen (no Accessibility needed).
    func hasVisibleWindow(_ pid: pid_t) -> Bool {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        return list.contains { ($0[kCGWindowOwnerPID as String] as? pid_t) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
    }

    /// Send one specific process the Apple Event that a Dock click sends ("reopen").
    func reopen(_ pid: pid_t) {
        let ev = NSAppleEventDescriptor(eventClass: AEEventClass(kCoreEventClass), eventID: AEEventID(kAEReopenApplication),
                                        targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid),
                                        returnID: AEReturnID(kAutoGenerateReturnID), transactionID: AETransactionID(kAnyTransactionID))
        do { _ = try ev.sendEvent(options: [.noReply], timeout: 2) }
        catch { Log.write("reopen \(pid) failed: \(error)") }
    }

    /// When the account's instance started, for the uptime in the panel.
    func started(_ id: String) -> Date? {
        demoStarts[id] ?? running[id].flatMap { NSRunningApplication(processIdentifier: $0)?.launchDate }
    }

    func openSkydive(_ s: SkydiveInstall? = nil) {
        refresh()
        guard let s = s ?? Skydive.preferred(skydives) else { return }
        Skydive.open(s, among: skydives) { [weak self] in self?.refresh() }
    }

    /// Quit the account and open it again once it has exited, so it runs the installed version.
    func restart(_ a: Account) {
        guard let pid = running[a.id], let app = NSRunningApplication(processIdentifier: pid) else { open(a); return }
        launching.insert(a.id)
        app.terminate()
        func wait(_ n: Int) {
            if app.isTerminated || n >= 80 { refresh(); open(a); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { wait(n + 1) }
        }
        wait(0)
    }

    func quit(_ a: Account) {
        if let pid = running[a.id] { NSRunningApplication(processIdentifier: pid)?.terminate() }
    }

    // MARK: hotkeys (control-option-1 ... 9)

    private func registerHotkeys() {
        for ref in hotkeys { if let ref { UnregisterEventHotKey(ref) } }
        hotkeys = []
        var zero: EventHotKeyRef?
        if !Skydive.installs(accounts).isEmpty {
            RegisterEventHotKey(UInt32(kVK_ANSI_0), UInt32(controlKey | optionKey),
                                EventHotKeyID(signature: OSType(0x4450_504C), id: 10), GetApplicationEventTarget(), 0, &zero)
            hotkeys.append(zero)
        }
        let codes = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9]
        for a in accounts {
            guard let n = a.hotkey, (1...9).contains(n) else { continue }
            var ref: EventHotKeyRef?
            let id = EventHotKeyID(signature: OSType(0x4450_504C), id: UInt32(n))   // 'DPPL'
            RegisterEventHotKey(UInt32(codes[n - 1]), UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref)
            hotkeys.append(ref)
        }
    }

    func handleHotkey(_ n: Int) {
        if n == 10 { openSkydive(); return }
        if let a = accounts.first(where: { $0.hotkey == n }) { open(a) }
    }
}
