<p align="center">
  <img src="docs/banner.png" alt="Doppel: every Claude and Codex account, side by side on one Mac" width="100%">
</p>

<p align="center">
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-1D1B18?logo=apple&logoColor=white">
  <img alt="Swift" src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white">
  <img alt="No dependencies" src="https://img.shields.io/badge/dependencies-none-34506B">
  <img alt="MIT licence" src="https://img.shields.io/badge/licence-MIT-5A7650">
</p>

Doppel is a small menu-bar app that runs several accounts of the Claude and ChatGPT (Codex) desktop
apps at the same time, each in its own window, with its own sign-in, chats, connectors and agent
config. You switch between them from the menu bar or with a hotkey, and each account can get its own
Dock icon so work and personal never get mixed up.

It is a handful of Swift files with no dependencies and no server. Setup is a single script that an
agent can also run for you.

## What you get

- **Separate accounts, real apps.** Every account is the actual Claude or ChatGPT app, so the Code
  tab, connectors and computer use keep working. Doppel only starts each instance with its own data
  folder and environment.
- **A panel in the menu bar.** It lists every account with a live dot, uptime and its hotkey. Click to
  open or switch, hover to quit. Pin it and it stays open as a small floating window.
- **Hotkeys.** <kbd>⌃</kbd> <kbd>⌥</kbd> <kbd>1</kbd> to <kbd>9</kbd> bring an account forward, or
  start it if it isn't running.
- **Its own Dock icon per account (optional).** Work accounts get a navy tile and personal ones a sage
  tile, for Claude and Codex alike, or the app's own icon with a small corner badge.
- **Updates that work with many windows open.** Both apps install updates only after every instance
  has quit. Doppel checks the downloaded update's signature, keeps a rollback copy, quits the accounts
  of that app, lets the update finish and reopens what was open.

## Install

You need macOS 14 or newer, Apple's command line tools, and the Claude and/or ChatGPT app in
`/Applications`.

```bash
xcode-select --install      # skip if you already have the command line tools
git clone https://github.com/dhruvmsheth/doppel.git
cd doppel && ./setup.sh
```

Setup asks what to call your accounts (for example `Work,Personal`), builds Doppel into
`~/Applications`, and then opens each account so you can sign in. Two things it can't do for you:

1. **Allow Accessibility** for Doppel when macOS asks (System Settings › Privacy & Security ›
   Accessibility). Without it, switching still works but macOS sometimes leaves the old window in front.
2. **Sign in** to each account in its own window. Doppel never sees or stores your credentials.

The first account of each app keeps the data it has today, so whoever is signed in now stays signed in.
Setup also offers to create a local code-signing identity in your login keychain. It lets macOS remember
Doppel's Accessibility permission across rebuilds, and the Dock icons below need it.

### Set it up with a coding agent

Setup has a no-questions mode, so Claude Code, Codex or any other agent can do the whole thing. Paste
this into your agent:

> Clone https://github.com/dhruvmsheth/doppel and read its AGENTS.md. Then set up Doppel for me with
> two Claude accounts (Work, Personal) and one Codex account (Work), with tinted Dock icons. Tell me
> what I still need to do myself.

The agent runs something like:

```bash
./setup.sh --claude Work,Personal --codex Work --icons tint --yes
```

and hands back the two steps above for you to finish.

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
| [`App.swift`](Sources/Doppel/App.swift) | Entry point, menu-bar scene and command line |
| [`Config.swift`](Sources/Doppel/Config.swift) | Accounts, settings and paths |
| [`Switcher.swift`](Sources/Doppel/Switcher.swift) | Finding, opening and focusing instances; hotkeys |
| [`Panel.swift`](Sources/Doppel/Panel.swift) | Menu-bar icon stack, panel and pinned window |
| [`Copies.swift`](Sources/Doppel/Copies.swift) | Building and signing per-account app copies |
| [`Icons.swift`](Sources/Doppel/Icons.swift) | Tint and badge icon styles, Doppel's own icon |
| [`Updates.swift`](Sources/Doppel/Updates.swift) | Verified updates and rollback |

## Good to know

- This relies on how the two apps behave today (`--user-data-dir`, `CLAUDE_CONFIG_DIR`, `CODEX_HOME`).
  None of it is an official, documented feature, so an update can change it.
- Opening an account's app directly from Finder or Spotlight opens the default account. Open accounts
  through Doppel.
- Doppel was built and tested on macOS 26 with Claude 19.28495 and ChatGPT 26.1212 on Apple silicon. It
  should build on Intel Macs too, but that hasn't been tested.

## Uninstall

```bash
./uninstall.sh
```

It removes the app and moves the account copies to the Trash. Your accounts' data folders are left in
place and listed, so you can keep using them or delete them yourself.

## Not affiliated

Doppel is an independent project. It is not made by, affiliated with or endorsed by Anthropic or OpenAI.
Claude is a trademark of Anthropic, and ChatGPT and Codex are trademarks of OpenAI. Doppel includes none
of their code or artwork; it launches the apps you have installed.

## Licence

[MIT](LICENSE)
