// Account copies (opt-in, experimental): each account can run from its own signed copy of its app,
// so macOS gives every account its own Dock tile with its own icon.
//
// A copy lives in ~/Library/Application Support/Doppel/Copies/<App> <Account>.app and is:
//  - an APFS clone of the installed app, so it costs only a few MB on disk;
//  - given its own bundle id (app.doppel.copy.<account>), Dock name and icon, with no URL
//    schemes (claude:// and similar links keep going to the real app);
//  - re-signed inside-out with the local identity "Doppel Local Signing", keeping each part's
//    entitlements minus the ones only the app maker's team can hold (keychain groups, associated
//    domains, push). So in a copy: passkeys and hardware keys don't work, the app's own updater
//    is off (Doppel rebuilds copies after the real app updates), and macOS asks once for the app's
//    "Safe Storage" keychain item (click Always Allow);
//  - stamped with a marker (Resources/doppel.json); a different app version or look rebuilds it.
// The copy is built on first open (about 3 seconds). If building fails, the plain app opens.

import AppKit

enum CopyError: LocalizedError {
    case failed(String)
    var errorDescription: String? { if case .failed(let s) = self { return s }; return nil }
}

enum Copies {
    static let schema = 1
    static var identityName: String { ConfigStore.current.copies?.identity ?? "Doppel Local Signing" }
    static var bundlePrefix: String { ConfigStore.current.copies?.bundlePrefix ?? "app.doppel.copy." }
    static var folder: URL { ConfigStore.current.copies?.folder.map { URL(fileURLWithPath: expand($0)) } ?? Paths.copies }
    static let lsregister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
    /// Entitlements tied to the app maker's Apple team. A self-signed copy can't carry them.
    static let restricted = ["com.apple.application-identifier", "com.apple.developer.team-identifier",
                             "com.apple.developer.associated-domains", "keychain-access-groups",
                             "com.apple.developer.aps-environment", "com.apple.developer.usernotifications.communication",
                             "com.apple.security.application-groups"]

    static func wanted(_ a: Account, style: IconStyle) -> Bool {
        style != .off && a.copy != false && a.appKind != nil
    }

    static func url(_ a: Account) -> URL { folder.appendingPathComponent("\(a.dockName).app") }
    static func bundleID(_ a: Account) -> String { bundlePrefix + a.id }

    struct Marker: Codable, Equatable { var schema: Int; var appVersion: String; var look: String }

    static func marker(_ a: Account, _ c: Config) -> Marker? {
        guard let v = bundleInfo(a.app)?["CFBundleVersion"] as? String else { return nil }
        let colors = (c.colors?[a.resolvedKind.rawValue] ?? []).joined(separator: ",")
        return Marker(schema: schema, appVersion: v, look: "\(c.icons.rawValue)|\(a.resolvedKind.rawValue)|\(a.name)|\(colors)")
    }

    static func isCurrent(_ a: Account, _ c: Config) -> Bool {
        let m = url(a).appendingPathComponent("Contents/Resources/doppel.json")
        guard let d = try? Data(contentsOf: m), let have = try? JSONDecoder().decode(Marker.self, from: d) else { return false }
        return have == marker(a, c)
    }

    /// The SHA-1 of "Doppel Local Signing" in the login keychain, if setup created it.
    static func identity() -> String? {
        let (_, out) = run("/usr/bin/security", ["find-identity", "-p", "codesigning"])
        for l in out.split(separator: "\n") where l.contains("\"\(identityName)\"") {
            let parts = l.split(separator: " ")
            if parts.count > 1 { return String(parts[1]) }
        }
        return nil
    }

    /// The copy's bundle, built or refreshed if needed.
    @discardableResult
    static func ensure(_ a: Account, _ c: Config) throws -> URL {
        if !isCurrent(a, c) { try build(a, c) }
        return url(a)
    }

    static func build(_ a: Account, _ c: Config) throws {
        let fm = FileManager.default
        guard let id = identity() else {
            throw CopyError.failed("the signing identity \"\(identityName)\" is missing; run ./setup.sh --icons")
        }
        guard let kind = a.appKind, let marker = marker(a, c) else { throw CopyError.failed("can't read \(a.app)") }
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let tmp = folder.appendingPathComponent(".build-\(a.id)")
        let work = folder.appendingPathComponent(".work-\(a.id)")
        try? fm.removeItem(at: tmp); try? fm.removeItem(at: work)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work); try? fm.removeItem(at: tmp) }

        let src = expand(a.app)
        var (code, out) = run("/bin/cp", ["-cR", src, tmp.path])
        if code != 0 { throw CopyError.failed("clone: \(out)") }
        let contents = tmp.appendingPathComponent("Contents")
        let res = contents.appendingPathComponent("Resources")

        // Info.plist: own identity, no URL schemes, no self-updates, our icon.
        let plist = contents.appendingPathComponent("Info.plist")
        guard let inf = NSMutableDictionary(contentsOf: plist) else { throw CopyError.failed("Info.plist") }
        inf["CFBundleIdentifier"] = bundleID(a)
        inf["CFBundleDisplayName"] = a.dockName
        inf.removeObject(forKey: "CFBundleURLTypes")
        inf.removeObject(forKey: "NSDockTilePlugIn")   // Codex's Dock plug-in would redraw the icon
        inf["SUEnableAutomaticChecks"] = false
        inf["SUAutomaticallyUpdate"] = false
        inf.removeObject(forKey: "CFBundleIconName")   // so macOS uses CFBundleIconFile
        inf["CFBundleIconFile"] = "doppel.icns"
        try? fm.removeItem(at: contents.appendingPathComponent("PlugIns"))

        // Codex swaps its Dock icon at runtime to the art in Resources (icon-codex*.png), which
        // would replace the copy's icon a moment after launch. Restyle those images too, so the
        // tile never changes. The original art is read first, before it is restyled.
        var art = NSWorkspace.shared.icon(forFile: src)
        if kind == .codex {
            if let codexArt = Icons.codexArt(src) { art = codexArt }
            for name in ((try? fm.contentsOfDirectory(atPath: res.path)) ?? [])
            where name.hasPrefix("icon-codex") || name.hasPrefix("icon-space") {
                let f = res.appendingPathComponent(name)
                if name.hasSuffix(".bundle") { try? fm.removeItem(at: f); continue }   // layered art: fall back to the PNGs
                guard name.hasSuffix(".png"), let img = NSImage(contentsOf: f) else { continue }
                let px = img.representations.first.map { CGFloat($0.pixelsWide) } ?? 1024
                if let png = Icons.render(a, c, kind: kind, art: img, size: px).representation(using: .png, properties: [:]) {
                    try png.write(to: f)
                }
            }
        }
        try Icons.writeICNS(a, c, kind: kind, art: art, to: res.appendingPathComponent("doppel.icns"), scratch: work)
        guard inf.write(to: plist, atomically: true) else { throw CopyError.failed("write Info.plist") }

        // Re-sign inside-out. Only the Electron parts are re-signed; separately signed nested apps
        // (Codex's helper apps, Sparkle) keep their own signatures.
        var loose: [String] = []
        let keep = [".app/", "Sparkle.framework/"]
        let e = fm.enumerator(at: contents, includingPropertiesForKeys: nil)
        while let u = e?.nextObject() as? URL {
            let rel = String(u.path.dropFirst(contents.path.count))
            if ["dylib", "node"].contains(u.pathExtension), !keep.contains(where: rel.contains) { loose.append(u.path) }
        }
        for f in loose { try sign(f, id: id, runtime: false) }

        let helpers = contents.appendingPathComponent("Helpers")
        for name in (try? fm.contentsOfDirectory(atPath: helpers.path)) ?? [] {
            let f = helpers.appendingPathComponent(name)
            try sign(f.path, id: id, entitlements: try entitlements(of: f.path, in: work, as: "h-\(name)"))
        }
        let fw = contents.appendingPathComponent("Frameworks")
        let fwItems = (try? fm.contentsOfDirectory(atPath: fw.path)) ?? []
        for name in fwItems where (name.hasSuffix(".framework") || name.hasSuffix(".dylib")) && name != "Sparkle.framework" {
            let f = fw.appendingPathComponent(name)
            // Codex keeps its Electron helper apps inside the framework.
            let inner = f.appendingPathComponent("Versions/Current/Helpers")
            for h in (try? fm.contentsOfDirectory(atPath: inner.path)) ?? [] where h.hasSuffix(".app") {
                let hp = inner.appendingPathComponent(h).path
                try sign(hp, id: id, entitlements: try entitlements(of: hp, in: work, as: "fh-\(h)"))
            }
            try sign(f.path, id: id, runtime: false)
        }
        for name in fwItems where name.hasSuffix(".app") {
            let f = fw.appendingPathComponent(name).path
            try sign(f, id: id, entitlements: try entitlements(of: f, in: work, as: "a-\(name)"))
        }
        try JSONEncoder().encode(marker).write(to: res.appendingPathComponent("doppel.json"))
        try sign(tmp.path, id: id, entitlements: try entitlements(of: src, in: work, as: "main"))
        (code, out) = run("/usr/bin/codesign", ["--verify", "--deep", "--strict", tmp.path])
        if code != 0 { throw CopyError.failed("signature check: \(out)") }

        // Swap in; the old copy goes to the Trash.
        let dest = url(a)
        if fm.fileExists(atPath: dest.path) { try fm.trashItem(at: dest, resultingItemURL: nil) }
        try fm.moveItem(at: tmp, to: dest)
        run(lsregister, ["-f", dest.path])
        Log.write("built copy \(dest.lastPathComponent) from \(kind.label) \(marker.appVersion)")
    }

    /// Remove every copy (used when icons are turned off from the command line, and by uninstall).
    static func removeAll() {
        for u in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        where u.pathExtension == "app" {
            run(lsregister, ["-u", u.path])
            try? FileManager.default.trashItem(at: u, resultingItemURL: nil)
        }
    }

    // MARK: signing

    /// The part's own entitlements minus the team-only ones, written to a plist for codesign.
    private static func entitlements(of path: String, in dir: URL, as name: String) throws -> URL {
        let (_, xml) = run("/usr/bin/codesign", ["-d", "--entitlements", ":-", path])
        var d: [String: Any] = [:]
        if let start = xml.range(of: "<?xml"), let data = String(xml[start.lowerBound...]).data(using: .utf8),
           let pl = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any] { d = pl }
        for k in restricted { d.removeValue(forKey: k) }
        d["com.apple.security.cs.disable-library-validation"] = true
        let out = dir.appendingPathComponent("\(name).plist")
        try PropertyListSerialization.data(fromPropertyList: d, format: .xml, options: 0).write(to: out)
        return out
    }

    private static func sign(_ path: String, id: String, entitlements: URL? = nil, runtime: Bool = true) throws {
        var a = ["--force", "--sign", id, "--timestamp=none"]
        if runtime { a += ["--options", "runtime"] }
        if let e = entitlements { a += ["--entitlements", e.path] }
        let (code, out) = run("/usr/bin/codesign", a + [path])
        if code != 0 { throw CopyError.failed("codesign \((path as NSString).lastPathComponent): \(out)") }
    }
}
