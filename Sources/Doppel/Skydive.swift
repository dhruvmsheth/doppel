// Skydive, the Codex app's voice and screen helper, when OpenAI has turned it on for an account.
//
// Codex installs Skydive into the account's own Codex folder (<CODEX_HOME>/skydive/Skydive.app),
// so each Codex account that has it gets its own copy. Only one Skydive can run at a time, so
// opening one account's Skydive quits another account's first. Control-option-0 opens the one
// used last.

import AppKit

struct SkydiveInstall: Identifiable, Hashable {
    let account: Account
    let url: URL
    var id: String { account.id }
}

enum Skydive {
    static let bundleID = "com.openai.sky.dive"
    private static let lastKey = "skydiveAccount"

    /// The account's Codex folder: its CODEX_HOME, or ~/.codex for the app's default.
    static func codexHome(_ a: Account) -> String { expand(a.env?["CODEX_HOME"] ?? "~/.codex") }

    static func installs(_ accounts: [Account]) -> [SkydiveInstall] {
        accounts.filter { $0.appKind == .codex }.compactMap { a in
            let u = URL(fileURLWithPath: codexHome(a)).appendingPathComponent("skydive/Skydive.app")
            return FileManager.default.fileExists(atPath: u.appendingPathComponent("Contents/MacOS/Skydive").path)
                ? SkydiveInstall(account: a, url: u) : nil
        }
    }

    /// The running Skydive, if any, and which install it was started from.
    static func running(_ installs: [SkydiveInstall]) -> (NSRunningApplication, SkydiveInstall?)? {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first else { return nil }
        let path = app.bundleURL?.standardizedFileURL.path
        return (app, installs.first { $0.url.standardizedFileURL.path == path })
    }

    static var last: String? {
        get { UserDefaults.standard.string(forKey: lastKey) }
        set { UserDefaults.standard.set(newValue, forKey: lastKey) }
    }

    /// The install control-option-0 opens: the one used last, else the first.
    static func preferred(_ installs: [SkydiveInstall]) -> SkydiveInstall? {
        installs.first { $0.id == last } ?? installs.first
    }

    /// Open this install's Skydive, quitting another account's Skydive first.
    @MainActor
    static func open(_ s: SkydiveInstall, among all: [SkydiveInstall], then done: @escaping @MainActor () -> Void = {}) {
        last = s.id
        if let (app, from) = running(all), from?.id != s.id {
            app.terminate()
            waitForExit(app, tries: 0) { launch(s, done) }
        } else {
            launch(s, done)
        }
    }

    @MainActor
    private static func launch(_ s: SkydiveInstall, _ done: @escaping @MainActor () -> Void) {
        let cfg = NSWorkspace.OpenConfiguration()
        cfg.activates = true
        Log.write("open skydive for \(s.account.id)")
        NSWorkspace.shared.openApplication(at: s.url, configuration: cfg) { _, err in
            if let err { Log.write("open skydive failed: \(err.localizedDescription)") }
            Task { @MainActor in done() }
        }
    }

    @MainActor
    private static func waitForExit(_ app: NSRunningApplication, tries: Int, _ next: @escaping @MainActor () -> Void) {
        if app.isTerminated || tries >= 40 { next(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { waitForExit(app, tries: tries + 1, next) }
    }

    static func quit(_ all: [SkydiveInstall]) { running(all)?.0.terminate() }
}
