// Accounts and settings, read from ~/.config/doppel/config.json.
//
// An account is one instance of the Claude or ChatGPT (Codex) desktop app with its own data
// folder (Electron's --user-data-dir) and its own environment (CLAUDE_CONFIG_DIR, CODEX_HOME),
// so sign-ins, chats and connectors never mix between accounts.

import AppKit

/// The desktop apps Doppel knows how to run more than once.
enum AppKind: String, Codable, CaseIterable, Identifiable {
    case claude, codex
    var id: String { rawValue }

    var bundleID: String { self == .claude ? "com.anthropic.claudefordesktop" : "com.openai.codex" }
    var defaultPath: String { self == .claude ? "/Applications/Claude.app" : "/Applications/ChatGPT.app" }
    /// What people call it in the panel: the ChatGPT app is the Codex app.
    var label: String { self == .claude ? "Claude" : "Codex" }
    /// The variable that points the app's agent (Claude Code / Codex) at its own config folder.
    var homeVariable: String { self == .claude ? "CLAUDE_CONFIG_DIR" : "CODEX_HOME" }

    static func of(appPath: String) -> AppKind? {
        let id = bundleInfo(appPath)?["CFBundleIdentifier"] as? String
        return allCases.first { $0.bundleID == id }
    }

    var isInstalled: Bool { FileManager.default.fileExists(atPath: defaultPath) }
}

enum AccountKind: String, Codable { case work, personal }

struct Account: Codable, Identifiable, Hashable {
    var id: String
    var name: String                 // "Work", "Personal", "Work 2"
    var app: String                  // path to Claude.app or ChatGPT.app
    var kind: AccountKind?           // decides the icon colour; guessed from the name when absent
    var detail: String?              // second line in the panel, such as the sign-in email
    var userDataDir: String?         // nil = the app's own default data folder
    var env: [String: String]?       // extra environment for this instance
    var hotkey: Int?                 // 1-9 => control-option-<n>
    var copy: Bool?                  // false = always open the plain app, even with icons on
}

/// How account copies look in the Dock.
enum IconStyle: String, Codable, CaseIterable {
    case off      // no copies: every account opens the plain app (default)
    case tint     // work tiles navy, personal tiles sage
    case badge    // the app's own icon with a work or personal badge in the corner

    var title: String {
        switch self {
        case .off: "Plain app icons"
        case .tint: "Tinted tiles"
        case .badge: "Corner badges"
        }
    }
}

/// Where account copies live and how they're signed. Only needed to adopt copies made by another
/// tool, so macOS keeps their keychain access, privacy permissions and Dock pins.
struct CopySettings: Codable {
    var folder: String?          // default ~/Library/Application Support/Doppel/Copies
    var bundlePrefix: String?    // default "app.doppel.copy."
    var identity: String?        // default "Doppel Local Signing"
}

struct Config: Codable {
    var icons: IconStyle = .off
    var copies: CopySettings?
    /// Optional tile gradients for `tint`, top colour then bottom, such as ["#34506B", "#1A2C40"].
    var colors: [String: [String]]?
    var accounts: [Account] = []

    init(icons: IconStyle = .off, colors: [String: [String]]? = nil, accounts: [Account] = []) {
        self.icons = icons; self.colors = colors; self.accounts = accounts
    }

    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        icons = try c.decodeIfPresent(IconStyle.self, forKey: .icons) ?? .off
        colors = try c.decodeIfPresent([String: [String]].self, forKey: .colors)
        copies = try c.decodeIfPresent(CopySettings.self, forKey: .copies)
        accounts = try c.decodeIfPresent([Account].self, forKey: .accounts) ?? []
    }
}

enum Paths {
    static let home = URL(fileURLWithPath: NSHomeDirectory())
    static let configDir = home.appendingPathComponent(".config/doppel")
    static let configFile = configDir.appendingPathComponent("config.json")
    static let support = home.appendingPathComponent("Library/Application Support/Doppel")
    static let accounts = support.appendingPathComponent("Accounts")
    static let copies = support.appendingPathComponent("Copies")
    static let rollback = support.appendingPathComponent("Rollback")
    static let logs = home.appendingPathComponent("Library/Logs/Doppel")
}

enum ConfigStore {
    static var lastError: String?
    /// The config last loaded, for code that has no Switcher at hand.
    nonisolated(unsafe) static var current = Config()

    static func load() -> Config {
        lastError = nil
        guard let data = try? Data(contentsOf: Paths.configFile) else {
            let c = starter()
            save(c)
            current = c
            return c
        }
        do { current = try JSONDecoder().decode(Config.self, from: data) }
        catch {
            lastError = "config.json could not be read: \(error.localizedDescription)"
            current = Config()
        }
        return current
    }

    static func save(_ c: Config) {
        try? FileManager.default.createDirectory(at: Paths.configDir, withIntermediateDirectories: true)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try? enc.encode(c).write(to: Paths.configFile)
    }

    /// First run without setup: one account for each installed app, using that app's own data.
    static func starter() -> Config {
        Config(accounts: AppKind.allCases.filter(\.isInstalled).map { k in
            Account(id: k.rawValue, name: "Main", app: k.defaultPath, kind: .work)
        }.enumerated().map { i, a in var a = a; a.hotkey = i + 1; return a })
    }

    /// Accounts for `doppel --init`. The first account of each app keeps the app's default data
    /// folder, so whoever is signed in today stays signed in; the others get their own folders.
    static func make(claude: [String], codex: [String]) -> [Account] {
        var out: [Account] = []
        for (k, names) in [(AppKind.claude, claude), (.codex, codex)] {
            for (i, name) in names.enumerated() {
                let slug = slugify(name)
                var a = Account(id: "\(k.rawValue)-\(slug)", name: name, app: k.defaultPath,
                                kind: name.lowercased().contains("personal") ? .personal : .work)
                if i > 0 {
                    a.userDataDir = "~/Library/Application Support/Doppel/Accounts/\(k.rawValue)-\(slug)"
                    a.env = [k.homeVariable: k == .claude ? "~/.claude-\(slug)" : "~/.codex-\(slug)"]
                }
                while out.contains(where: { $0.id == a.id }) { a.id += "-2" }
                out.append(a)
            }
        }
        for i in out.indices where i < 9 { out[i].hotkey = i + 1 }
        return out
    }

    static func slugify(_ s: String) -> String {
        let parts = s.lowercased().split { !$0.isLetter && !$0.isNumber }
        return parts.isEmpty ? "account" : parts.joined(separator: "-")
    }
}

extension Account {
    var appKind: AppKind? { AppKind.of(appPath: app) }
    var appLabel: String { appKind?.label ?? (app as NSString).lastPathComponent.replacingOccurrences(of: ".app", with: "") }
    var resolvedKind: AccountKind { kind ?? (name.lowercased().contains("personal") ? .personal : .work) }
    var isPersonal: Bool { resolvedKind == .personal }
    /// "Work 2" -> 2, shown on the corner badge when someone has two accounts of one kind.
    var number: Int? { name.split(separator: " ").last.flatMap { Int($0) } }
    /// The copy's name in the Dock and in Finder: "Claude Work", "Codex Personal".
    var dockName: String { "\(appLabel) \(name)" }
}

func expand(_ path: String) -> String { (path as NSString).expandingTildeInPath }

func bundleInfo(_ app: String) -> [String: Any]? {
    NSDictionary(contentsOfFile: expand(app) + "/Contents/Info.plist") as? [String: Any]
}

enum Log {
    static func write(_ line: String, to file: String = "doppel.log") {
        try? FileManager.default.createDirectory(at: Paths.logs, withIntermediateDirectories: true)
        let f = Paths.logs.appendingPathComponent(file)
        let data = Data("\(ISO8601DateFormatter().string(from: Date())) \(line)\n".utf8)
        if let h = try? FileHandle(forWritingTo: f) { h.seekToEndOfFile(); h.write(data); try? h.close() }
        else { try? data.write(to: f) }
    }
}

/// Run a command line tool and return its exit code and combined output.
@discardableResult
func run(_ tool: String, _ args: [String]) -> (Int32, String) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = pipe
    do { try p.run() } catch { return (-1, "\(error)") }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, String(decoding: data, as: UTF8.self))
}
