# Reference

## Configuration

Accounts live in `~/.config/doppel/config.json`. Setup writes it, and you can edit it by hand at any
time (menu › Edit accounts…, then Reload accounts).

```json
{
  "icons": "tint",
  "accounts": [
    { "id": "claude-work", "name": "Work", "app": "/Applications/Claude.app", "kind": "work",
      "detail": "you@company.com", "hotkey": 1 },
    { "id": "claude-personal", "name": "Personal", "app": "/Applications/Claude.app", "kind": "personal",
      "userDataDir": "~/Library/Application Support/Doppel/Accounts/claude-personal",
      "env": { "CLAUDE_CONFIG_DIR": "~/.claude-personal" }, "hotkey": 2 },
    { "id": "codex-work", "name": "Work", "app": "/Applications/ChatGPT.app", "kind": "work", "hotkey": 3 }
  ]
}
```

| Field | What it does |
| --- | --- |
| `id` | Short name used by the command line, such as `doppel --open claude-work`. |
| `name` | Shown in the panel and the Dock, such as "Claude Personal". |
| `app` | The app to run: `/Applications/Claude.app` or `/Applications/ChatGPT.app`. |
| `kind` | `work` or `personal`. Picks the icon colour. Guessed from the name if left out. |
| `detail` | Optional second line in the panel, such as the email you signed in with. |
| `userDataDir` | The app's data folder for this account. Leave it out to use the app's normal one. |
| `env` | Extra environment. `CLAUDE_CONFIG_DIR` and `CODEX_HOME` keep each account's Claude Code and Codex agent config apart. |
| `hotkey` | 1 to 9, for <kbd>⌃</kbd> <kbd>⌥</kbd> and that number. |
| `copy` | Set to `false` to keep this account on the plain app even when Dock icons are on. |

At the top level, `icons` is `off`, `tint` or `badge`, and `colors` overrides the tint gradients:

```json
"colors": { "work": ["#3B4A6B", "#1F2740"], "personal": ["#C08457", "#7A4E2E"] }
```

`copies` is only for adopting Dock copies that another tool already made. Keeping their folder,
bundle id prefix and signing identity means macOS keeps their keychain access, privacy permissions
and Dock pins:

```json
"copies": { "folder": "~/Library/Application Support/Old Tool/Instances",
            "bundlePrefix": "com.example.old-tool.", "identity": "Old Tool Local Signing" }
```

## Command line

The app binary doubles as a command line tool:

```bash
alias doppel=~/Applications/Doppel.app/Contents/MacOS/Doppel
doppel --status                # every account and whether it is running
doppel --open claude-personal  # open or bring forward
doppel --icons tint            # off, tint or badge
doppel --preview-icons ~/Desktop/icons   # try a style without building copies
doppel --check-updates
doppel --update claude         # or chatgpt
doppel --rollback claude
doppel --help
```

## How it works

Claude and ChatGPT are Electron apps, and Electron accepts `--user-data-dir`, which moves everything an
instance stores (sign-in, cookies, settings, local chats) into another folder. Doppel launches each
account as a new instance of the app with its own folder, plus `CLAUDE_CONFIG_DIR` or `CODEX_HOME` so
the built-in agent keeps its own config, history and keys too. It finds which instance belongs to which
account by reading each running process's arguments, so it never loses track after a restart.

Switching uses the Accessibility API to raise the right window of the right instance, because several
instances of one app share a bundle id and ordinary activation can't tell them apart.

The code is small enough to read in one sitting:

| File | |
| --- | --- |
| [`App.swift`](../Sources/Doppel/App.swift) | Entry point, menu-bar scene and command line |
| [`Config.swift`](../Sources/Doppel/Config.swift) | Accounts, settings and paths |
| [`Switcher.swift`](../Sources/Doppel/Switcher.swift) | Finding, opening and focusing instances; hotkeys |
| [`Panel.swift`](../Sources/Doppel/Panel.swift) | Menu-bar icon stack, panel and pinned window |
| [`Copies.swift`](../Sources/Doppel/Copies.swift) | Building and signing per-account app copies |
| [`Icons.swift`](../Sources/Doppel/Icons.swift) | Tint and badge icon styles, Doppel's own icon |
| [`Updates.swift`](../Sources/Doppel/Updates.swift) | Verified updates and rollback |

## Per-account Dock icons

macOS draws one Dock tile per app bundle, and it won't let one app draw on another app's tile. To give
each account a tile of its own, Doppel runs that account from its own copy of the app:

1. It clones the installed app with APFS, so a copy costs a few MB, not hundreds.
2. It gives the copy its own bundle id, Dock name and icon. The icon is made on your Mac from the app
   you have installed; Doppel ships no app artwork.
3. It re-signs the copy with a signing identity that setup creates in your login keychain
   (`Doppel Local Signing`). The identity is only used on your Mac.

Copies are built the first time you open an account (about 3 seconds) and rebuilt by themselves when
the real app updates. You can switch styles from the menu at any time, and `off` puts every account
back on the plain app.

The re-signing has costs, so this part is **opt-in and experimental**:

- A copy can't keep entitlements that only Anthropic's or OpenAI's developer team can hold. Passkeys,
  hardware security keys and some enterprise sign-ins don't work in a copy. Keep one account on the
  plain app (`"copy": false`) if you need them.
- Each copy asks once for its app's "Safe Storage" keychain item. Click **Always Allow**.
- A copy's own updater is off. Update the real app (Doppel's Update button does it safely) and the
  copies follow.
- Don't pin a copy in the Dock. A Dock click starts it without its data folder. Use Doppel instead.
- If Claude or ChatGPT changes how its app is put together, copies may stop launching until Doppel is
  fixed. When a copy fails to build, Doppel opens the plain app instead. Your data is stored outside
  the copies, so a broken copy never costs you a chat.

## Skydive

Skydive is the Codex app's voice and screen helper. OpenAI turns it on per ChatGPT account, so it
needs an account signed in with ChatGPT, not an API key. Codex installs it into that account's
Codex folder (`<CODEX_HOME>/skydive/Skydive.app`). When any account has it, Doppel adds a Skydive
row and <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>0</kbd>. Only one Skydive runs at a time: picking another
account's Skydive quits the running one first.

## Good to know

- This relies on how the two apps behave today (`--user-data-dir`, `CLAUDE_CONFIG_DIR`, `CODEX_HOME`).
  None of it is an official, documented feature, so an update can change it.
- Opening an account's app directly from Finder or Spotlight opens the default account. Open accounts
  through Doppel.
- Doppel was built and tested on macOS 26 with Claude 19.28495 and ChatGPT 26.1212 on Apple silicon. It
  should build on Intel Macs too, but that hasn't been tested.

