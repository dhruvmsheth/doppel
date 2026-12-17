<h1 align="center">Doppel</h1>

<p align="center">Run every Claude and Codex account side by side on your Mac.</p>

<p align="center">
  <img src="docs/screenshot.png" alt="Doppel's panel dropping from the Mac menu bar, listing two Claude and two Codex accounts" width="100%">
</p>

Doppel is a menu-bar app for people with more than one Claude or ChatGPT (Codex) account, such as
work and personal. Each account runs as its own copy of the real desktop app, with its own sign-in,
chats and agent settings, and you switch between them from the menu bar or with
<kbd>⌃</kbd><kbd>⌥</kbd><kbd>1</kbd>–<kbd>9</kbd>. Optionally, each account gets its own Dock icon:
navy for work, sage for personal.

## Install

Needs macOS 14 or newer and the Claude and/or ChatGPT app in `/Applications`.

```bash
git clone https://github.com/dhruvmsheth/doppel.git && cd doppel && ./setup.sh
```

Setup asks what to call your accounts, builds Doppel, and opens each account so you can sign in.
Your current sign-ins stay as they are. If it asks for Apple's command line tools, install them and
run it again.

## Set up with an agent

Paste this into Claude Code, Codex or any coding agent:

```text
Clone https://github.com/dhruvmsheth/doppel and follow its AGENTS.md to set up Doppel on my Mac.
I want two Claude accounts (Work, Personal) and one Codex account (Work), with tinted Dock icons.
When you're done, tell me what I still need to do myself.
```

It runs `./setup.sh` with your answers and leaves you two things to do: allow Doppel under
**Privacy & Security › Accessibility**, and sign in to each account.

## Dock icons

Per-account Dock icons are optional and experimental. To give an account its own tile, Doppel runs it
from a re-signed copy of the app. That copy can't use passkeys or hardware security keys, and macOS
asks once for keychain access (click **Always Allow**). Turn them on in setup, from the menu, or with
`./setup.sh --icons tint`. Choosing **Plain app icons** turns them off again.

## More

- [Reference](docs/reference.md): the config file, the command line, and how it works.
- `./uninstall.sh` removes Doppel. Your accounts' chats and sign-ins are left in place.

Doppel is an independent project, not affiliated with Anthropic or OpenAI. Claude, ChatGPT and Codex
are their trademarks; Doppel launches the apps you have installed and includes none of their code.

[MIT licence](LICENSE)
