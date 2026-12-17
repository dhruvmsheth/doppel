# Notes for coding agents

This file is for Claude Code, Codex and other agents asked to set up or change Doppel.

## Setting Doppel up for someone

1. Check the basics: macOS 14 or newer (`sw_vers`), command line tools (`xcode-select -p`), and which
   apps are installed (`/Applications/Claude.app`, `/Applications/ChatGPT.app`). If the command line
   tools are missing, run `xcode-select --install` and ask the person to finish that installer.
2. Ask the person what accounts they want if they haven't said, for example two Claude accounts called
   Work and Personal. Ask whether they want per-account Dock icons (`--icons tint` or `badge`) and say
   that this part is experimental (see the README).
3. Run setup without questions:

   ```bash
   ./setup.sh --claude Work,Personal --codex Work --icons tint --yes
   ```

   `--yes` keeps an existing `~/.config/doppel/config.json` unless account names are given. Leave out
   `--icons` for plain app icons. With `--yes`, setup also creates the local signing identity
   "Doppel Local Signing" in the login keychain; tell the person it did.
4. Check the result with `~/Applications/Doppel.app/Contents/MacOS/Doppel --status`.
5. Tell the person what only they can do:
   - allow Doppel under System Settings › Privacy & Security › Accessibility;
   - click **Always Allow** on each "Safe Storage" keychain prompt (Dock icons only);
   - sign in to each account in its own window (open one with `Doppel --open <id>`).

## Rules

- Never type, paste or store anyone's passwords, API keys or tokens. Each app signs itself in.
- Never quit the person's running Claude or ChatGPT windows without asking; they may have work open.
  `setup.sh` itself never quits them.
- Never delete an account's data folder (`userDataDir`, `CLAUDE_CONFIG_DIR`, `CODEX_HOME`). That is
  where their chats and sign-ins live.

## Changing the code

- Build with `scripts/build.sh` (add `--install` to copy into `~/Applications`). There is no Xcode
  project and there are no packages; keep it that way.
- To try icon styles without building copies: `Doppel --preview-icons <folder>`.
- `Doppel --snapshot docs/screenshot.png` redraws the README screenshot from demo accounts (run it with
  `CFFIXED_USER_HOME` set to a scratch folder so it can't touch a real config).
