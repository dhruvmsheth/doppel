// Safe updates for Claude and ChatGPT (Codex) when several accounts are open.
//
// Both apps download updates by themselves but install them only once every instance of the app
// has quit (Claude uses Squirrel/ShipIt, ChatGPT uses Sparkle). With several accounts open that
// never happens on its own. "Update" here:
//   1. finds the downloaded update and checks its signature and developer team,
//   2. keeps an instant APFS clone of the current app in
//      ~/Library/Application Support/Doppel/Rollback (the newest two per app),
//   3. quits every account of that app and lets the app's own installer finish, installing the
//      verified download itself only if that installer doesn't,
//   4. reopens the accounts that were open (their copies rebuild from the new version).
// "Roll back" puts the newest clone back; the replaced app goes to the Trash.

import AppKit

struct AppTarget: Identifiable {
    let kind: AppKind
    var id: String { kind == .claude ? "claude" : "chatgpt" }
    var name: String { kind == .claude ? "Claude" : "ChatGPT" }
    var path: String { kind.defaultPath }
    var bundleID: String { kind.bundleID }
    /// The Apple developer team that signs the real app; an update signed by anyone else is refused.
    var team: String { kind == .claude ? "Q6L2SF6YDW" : "2DC432GLL2" }

    /// The installed apps, in panel order.
    static var all: [AppTarget] { AppKind.allCases.filter(\.isInstalled).map(AppTarget.init) }
}

struct UpdateInfo {
    var installed: String = "?"
    var staged: String?          // newer version already downloaded and verified
    var stagedPath: String?
    var rollback: String?        // newest rollback copy's version
    var remoteURL: String?       // newer version published but not downloaded yet (ChatGPT)
}

func shortVersion(_ app: String) -> String {
    bundleInfo(app)?["CFBundleShortVersionString"] as? String ?? "?"
}

func versionGreater(_ a: String, _ b: String) -> Bool {
    let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
    for i in 0..<max(x.count, y.count) {
        let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
        if l != r { return l > r }
    }
    return false
}

func firstGroup(_ pattern: String, in s: String) -> String? {
    guard let re = try? NSRegularExpression(pattern: pattern),
          let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)), let r = Range(m.range(at: 1), in: s) else { return nil }
    return String(s[r])
}

func teamID(_ path: String) -> String? {
    let (_, out) = run("/usr/bin/codesign", ["-dv", path])
    return out.split(separator: "\n").first { $0.hasPrefix("TeamIdentifier=") }.map { String($0.dropFirst(15)) }
}

func signatureOK(_ path: String, team: String) -> Bool {
    run("/usr/bin/codesign", ["--verify", "--deep", "--strict", path]).0 == 0 && teamID(path) == team
}

@MainActor
final class Updater: ObservableObject {
    @Published var info: [String: UpdateInfo] = [:]
    @Published var busy: String?           // app id being updated
    @Published var message: String?
    unowned let model: Switcher

    static let rollbackDir = Paths.rollback

    init(model: Switcher) { self.model = model; check() }

    func say(_ s: String) {
        message = s
        FileHandle.standardError.write((s + "\n").data(using: .utf8)!)
        Log.write(s, to: "updates.log")
    }

    func check() {
        for t in AppTarget.all {
            var i = UpdateInfo(installed: shortVersion(t.path))
            if let (v, p) = stagedUpdate(t) { i.staged = v; i.stagedPath = p }
            i.rollback = rollbacks(t).first.map { shortVersion($0.path) }
            info[t.id] = i
        }
        Task { await checkRemote() }
    }

    // MARK: ChatGPT's published feed
    // Account copies can't install ChatGPT's own (delta) updates, and the real app only downloads
    // updates while it runs, which it never does when every account runs from a copy. So read the
    // same Sparkle feed the app uses and download the full, OpenAI-signed build ourselves.

    static let chatgptFeed = URL(string: "https://persistent.oaistatic.com/codex-app-prod/appcast.xml")!

    func checkRemote() async {
        guard let t = AppTarget.all.first(where: { $0.id == "chatgpt" }), info[t.id]?.staged == nil,
              let (data, _) = try? await URLSession.shared.data(from: Self.chatgptFeed),
              let xml = String(data: data, encoding: .utf8),
              let item = xml.range(of: "<item>").map({ String(xml[$0.upperBound...]) }),
              let v = firstGroup("<sparkle:shortVersionString>([^<]+)<", in: item),
              let url = firstGroup("url=\"([^\"]+\\.zip)\"", in: item),
              versionGreater(v, shortVersion(t.path)) else { return }
        info[t.id]?.staged = v
        info[t.id]?.remoteURL = url
    }

    /// Download and unpack the published build; the signature is checked by update() as usual.
    func download(_ t: AppTarget, from url: String, version v: String) async -> (String, String)? {
        guard let u = URL(string: url) else { return nil }
        say("Downloading \(t.name) \(v)…")
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("doppel-\(t.id)-\(v)")
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let (file, _) = try? await URLSession.shared.download(from: u) else { say("Could not download \(t.name) \(v)."); return nil }
        let zip = dir.appendingPathComponent("update.zip")
        try? FileManager.default.moveItem(at: file, to: zip)
        let out = dir.appendingPathComponent("x")
        let code = await Task.detached { run("/usr/bin/ditto", ["-x", "-k", zip.path, out.path]).0 }.value
        let app = out.appendingPathComponent((t.path as NSString).lastPathComponent).path
        guard code == 0, bundleInfo(app)?["CFBundleIdentifier"] as? String == t.bundleID else { say("The \(t.name) download was not a valid app."); return nil }
        return (shortVersion(app), app)
    }


    // MARK: finding the downloaded update

    func stagedUpdate(_ t: AppTarget) -> (String, String)? {
        let cur = shortVersion(t.path)
        var candidates: [String] = []
        let caches = NSHomeDirectory() + "/Library/Caches"
        if t.id == "claude" {
            let dir = caches + "/\(t.bundleID).ShipIt"
            if let st = NSDictionary(contentsOfFile: dir + "/ShipItState.plist"),
               let u = st["updateBundleURL"] as? String, let url = URL(string: u) { candidates.append(url.path) }
            for d in (try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [] where d.hasPrefix("update.") {
                for a in (try? FileManager.default.contentsOfDirectory(atPath: dir + "/" + d)) ?? [] where a.hasSuffix(".app") {
                    candidates.append(dir + "/" + d + "/" + a)
                }
            }
        } else {
            // Sparkle keeps extracted updates under Installation/<id>/<random>/ChatGPT.app
            let base = caches + "/\(t.bundleID)/org.sparkle-project.Sparkle"
            if let e = FileManager.default.enumerator(atPath: base) {
                while let rel = e.nextObject() as? String {
                    if rel.hasSuffix(".app") { candidates.append(base + "/" + rel); e.skipDescendants() }
                    if rel.split(separator: "/").count > 5 { e.skipDescendants() }
                }
            }
        }
        var best: (String, String)?
        for p in candidates where FileManager.default.fileExists(atPath: p) {
            guard bundleInfo(p)?["CFBundleIdentifier"] as? String == t.bundleID else { continue }
            let v = shortVersion(p)
            if versionGreater(v, cur), best == nil || versionGreater(v, best!.0) { best = (v, p) }
        }
        return best
    }

    // MARK: rollback copies

    func rollbacks(_ t: AppTarget) -> [URL] {
        let fm = FileManager.default
        let items = (try? fm.contentsOfDirectory(at: Self.rollbackDir, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return items.filter { $0.lastPathComponent.hasPrefix(t.name + " ") && $0.pathExtension == "app" }
            .sorted {
                let a = (try? $0.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                let b = (try? $1.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
                return a > b
            }
    }

    /// Instant copy (APFS clone) of the installed app; keeps the newest two per app, older ones go to the Trash.
    func snapshot(_ t: AppTarget) -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(at: Self.rollbackDir, withIntermediateDirectories: true)
        let dest = Self.rollbackDir.appendingPathComponent("\(t.name) \(shortVersion(t.path)).app")
        if !fm.fileExists(atPath: dest.path) {
            let (code, out) = run("/bin/cp", ["-cR", t.path, dest.path])
            if code != 0 { say("Could not keep a rollback copy of \(t.name): \(out)"); return false }
        }
        // Keep the copy out of LaunchServices so links and Spotlight never open the old version.
        run(Copies.lsregister, ["-u", dest.path])
        for old in rollbacks(t).dropFirst(2) { try? fm.trashItem(at: old, resultingItemURL: nil) }
        return true
    }

    // MARK: quitting and reopening

    func instances(_ t: AppTarget) -> [NSRunningApplication] {
        let copies = Set(model.accounts.filter { $0.appKind == t.kind }.map(Copies.bundleID))
        return NSWorkspace.shared.runningApplications.filter {
            $0.bundleIdentifier == t.bundleID || copies.contains($0.bundleIdentifier ?? "")
        }
    }

    func quitAll(_ t: AppTarget, timeout: TimeInterval = 40) async -> Bool {
        for a in instances(t) { a.terminate() }
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if instances(t).isEmpty { return true }
            try? await Task.sleep(for: .milliseconds(300))
        }
        return instances(t).isEmpty
    }

    func installerRunning(_ t: AppTarget) -> Bool {
        let (_, out) = run("/bin/ps", ["-axo", "command="])
        return out.split(separator: "\n").contains { l in
            t.id == "claude" ? (l.contains("/ShipIt ") && l.contains(t.bundleID))
                             : (l.contains("Sparkle") && (l.contains("Autoupdate") || l.contains("Installer")) && l.contains(t.bundleID))
        }
    }

    // MARK: update

    func update(_ t: AppTarget) async {
        guard busy == nil else { return }
        busy = t.id; defer { busy = nil; check() }
        let before = shortVersion(t.path)
        var found = stagedUpdate(t)
        if found == nil, let url = info[t.id]?.remoteURL, let v = info[t.id]?.staged { found = await download(t, from: url, version: v) }
        guard let (v, staged) = found else {
            say("\(t.name) \(before): no newer version downloaded yet. \(t.name) downloads updates by itself while it runs.")
            return
        }
        say("Checking the signature of \(t.name) \(v)…")
        guard signatureOK(staged, team: t.team) else {
            say("\(t.name) \(v) failed its signature check, so it was not installed."); return
        }
        guard snapshot(t) else { return }

        if t.id == "claude" { pointShipItAtApplications(t) }
        let reopen = model.accounts.filter { model.running[$0.id] != nil && $0.appKind == t.kind }
        say("Quitting \(instances(t).count) \(t.name) window(s)…")
        guard await quitAll(t) else {
            say("\(t.name) did not quit (an unsaved dialog?). Nothing was updated."); return
        }
        // The app's own installer usually takes over now.
        let end = Date().addingTimeInterval(150)
        try? await Task.sleep(for: .seconds(2))
        while Date() < end, installerRunning(t), shortVersion(t.path) == before {
            try? await Task.sleep(for: .milliseconds(500))
        }
        try? await Task.sleep(for: .seconds(2))
        if !versionGreater(shortVersion(t.path), before) {
            if installerRunning(t) { say("\(t.name)'s own installer is still busy; leaving it to finish."); return }
            say("Installing \(t.name) \(v)…")
            if !(await install(t, staged: staged)) { await reopenAll(reopen); return }
        }
        say("Updated \(t.name) \(before) → \(shortVersion(t.path)). Reopening your accounts…")
        // ShipIt may have relaunched one plain instance; let the switcher open each account its own way.
        _ = await quitAll(t, timeout: 15)
        await reopenAll(reopen)
        say("Updated \(t.name) \(before) → \(shortVersion(t.path)).")
    }

    /// If a copy downloaded the update, ShipIt would install it over that copy.
    func pointShipItAtApplications(_ t: AppTarget) {
        let f = NSHomeDirectory() + "/Library/Caches/\(t.bundleID).ShipIt/ShipItState.plist"
        guard let st = NSMutableDictionary(contentsOfFile: f) else { return }
        let want = URL(fileURLWithPath: t.path, isDirectory: true).absoluteString
        if (st["targetBundleURL"] as? String) != want {
            st["targetBundleURL"] = want
            st.write(toFile: f, atomically: true)
        }
    }

    /// Move the verified download into place; the old app goes to the Trash (a clone is in Rollback).
    func install(_ t: AppTarget, staged: String) async -> Bool {
        let fm = FileManager.default
        var trashed: NSURL?
        do { try fm.trashItem(at: URL(fileURLWithPath: t.path), resultingItemURL: &trashed) }
        catch { say("Could not move the old \(t.name) aside (\(error.localizedDescription)). Nothing changed."); return false }
        do { try fm.moveItem(atPath: staged, toPath: t.path) }
        catch {
            if let back = trashed as URL? { try? fm.moveItem(at: back, to: URL(fileURLWithPath: t.path)) }
            say("Could not move \(t.name) into place (\(error.localizedDescription)); the old one was put back.")
            return false
        }
        return true
    }

    func reopenAll(_ list: [Account]) async {
        for p in list {
            model.open(p)
            try? await Task.sleep(for: .seconds(2))
        }
    }

    // MARK: rollback

    func rollback(_ t: AppTarget) async {
        guard busy == nil, let copy = rollbacks(t).first else { say("No rollback copy of \(t.name) yet."); return }
        busy = t.id; defer { busy = nil; check() }
        let reopen = model.accounts.filter { model.running[$0.id] != nil && $0.appKind == t.kind }
        let target = shortVersion(copy.path), before = shortVersion(t.path)
        guard signatureOK(copy.path, team: t.team) else { say("The rollback copy of \(t.name) fails its signature check."); return }
        guard await quitAll(t) else { say("\(t.name) did not quit. Nothing changed."); return }
        if !(await install(t, staged: copy.path)) { await reopenAll(reopen); return }
        await reopenAll(reopen)
        say("Rolled \(t.name) back \(before) → \(target). It will offer the update again later.")
    }
}
