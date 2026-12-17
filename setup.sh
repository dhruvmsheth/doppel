#!/bin/bash
# Doppel setup: build, install, write your accounts, and walk you through signing in.
#
#   ./setup.sh                                   ask a few questions
#   ./setup.sh --claude Work,Personal --codex Work --icons tint --yes
#                                                no questions (for scripts and coding agents)
#
# Options:
#   --claude <names>   Claude accounts, comma-separated (first one keeps Claude's current sign-in)
#   --codex <names>    Codex accounts, comma-separated (first one keeps Codex's current sign-in)
#   --icons [style]    per-account Dock icons: tint (default when given), badge or off
#   --yes              don't ask anything (an existing config is kept unless you name accounts)
#   --force            replace an existing ~/.config/doppel/config.json
#   --no-signin        skip the sign-in walk-through at the end
set -euo pipefail

root="$(cd "$(dirname "$0")" && pwd)"
app="$HOME/Applications/Doppel.app"
bin="$app/Contents/MacOS/Doppel"
config="$HOME/.config/doppel/config.json"
identity_name="Doppel Local Signing"

claude="" codex="" icons="" yes=0 force=0 signin=1
while [[ $# -gt 0 ]]; do
  case "$1" in
    --claude) claude="${2:-}"; shift 2 ;;
    --codex) codex="${2:-}"; shift 2 ;;
    --icons)
      if [[ "${2:-}" =~ ^(tint|badge|off)$ ]]; then icons="$2"; shift 2; else icons="tint"; shift; fi ;;
    --yes|-y) yes=1; shift ;;
    --force) force=1; shift ;;
    --no-signin) signin=0; shift ;;
    -h|--help) sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "Unknown option: $1 (see ./setup.sh --help)" >&2; exit 2 ;;
  esac
done

bold=$'\033[1m' dim=$'\033[2m' green=$'\033[32m' yellow=$'\033[33m' reset=$'\033[0m'
step() { printf '\n%s==>%s %s%s%s\n' "$green" "$reset" "$bold" "$1" "$reset"; }
note() { printf '    %s\n' "$1"; }
warn() { printf '    %s%s%s\n' "$yellow" "$1" "$reset"; }
ask() {   # ask "question" default -> echoes the answer
  local a
  if [[ $yes -eq 1 ]]; then echo "$2"; return; fi
  read -r -p "    $1 ${dim}[$2]${reset} " a </dev/tty || true
  echo "${a:-$2}"
}
yesno() { [[ "$(ask "$1 (y/n)" "$2")" =~ ^[Yy] ]]; }

# ---------------------------------------------------------------- 1. checks
step "Checking this Mac"
major="$(sw_vers -productVersion | cut -d. -f1)"
if [[ "$major" -lt 14 ]]; then echo "Doppel needs macOS 14 Sonoma or newer." >&2; exit 1; fi
if ! xcode-select -p >/dev/null 2>&1 || ! command -v swiftc >/dev/null; then
  warn "Apple's command line tools are missing. A window will open to install them."
  xcode-select --install 2>/dev/null || true
  echo "    Run ./setup.sh again once they are installed."
  exit 1
fi
have_claude=0 have_codex=0
[[ -d /Applications/Claude.app ]] && have_claude=1
[[ -d /Applications/ChatGPT.app ]] && have_codex=1
note "macOS $(sw_vers -productVersion), $(swiftc --version 2>&1 | head -1 | sed 's/.*Swift version \([0-9.]*\).*/Swift \1/')"
note "Claude app:  $([[ $have_claude -eq 1 ]] && echo installed || echo 'not installed (claude.ai/download)')"
note "ChatGPT app: $([[ $have_codex -eq 1 ]] && echo installed || echo 'not installed (openai.com/chatgpt/download)')"

# ---------------------------------------------------------------- 2. accounts
step "Accounts"
write_config=1
if [[ -f "$config" && $force -eq 0 ]]; then
  if [[ -z "$claude$codex" ]] && { [[ $yes -eq 1 ]] || ! yesno "Replace your existing accounts in $config?" n; }; then
    write_config=0
    note "Keeping $config"
  else
    force=1
  fi
fi
if [[ $write_config -eq 1 ]]; then
  if [[ -z "$claude$codex" ]]; then
    note "Name each account; the first of each app keeps the sign-in it has today."
    [[ $have_claude -eq 1 ]] && claude="$(ask "Claude accounts, comma-separated:" "Work,Personal")"
    [[ $have_codex -eq 1 ]] && codex="$(ask "Codex accounts, comma-separated:" "Work,Personal")"
  fi
  if [[ -z "$claude$codex" ]]; then
    echo "    No accounts given and neither app is installed. Install Claude or ChatGPT first." >&2; exit 1
  fi
fi

# ---------------------------------------------------------------- 3. icons
step "Dock icons"
if [[ -z "$icons" && $write_config -eq 1 ]]; then
  note "Optional: give each account its own Dock icon (work navy, personal sage). It runs each"
  note "account from a re-signed copy of its app, which is experimental. See the README."
  if yesno "Turn on per-account Dock icons?" n; then icons="tint"; else icons="off"; fi
fi
[[ -z "$icons" ]] && icons="$(sed -n 's/.*"icons" *: *"\([a-z]*\)".*/\1/p' "$config" 2>/dev/null | head -1)"
icons="${icons:-off}"
note "Style: $icons"

# A stable local signing identity keeps the Accessibility permission across rebuilds, and the
# Dock icon copies need it. It lives in your login keychain and signs only on this Mac.
if ! security find-identity -p codesigning 2>/dev/null | grep -q "\"$identity_name\""; then
  if [[ "$icons" != "off" ]] || yesno "Create a local signing identity so macOS remembers Doppel's permissions?" y; then
    tmp="$(mktemp -d)"
    trap 'rm -rf "$tmp"' EXIT
    /usr/bin/openssl req -x509 -newkey rsa:2048 -nodes -days 3650 -subj "/CN=$identity_name" \
      -keyout "$tmp/key.pem" -out "$tmp/cert.pem" \
      -addext "basicConstraints=critical,CA:false" -addext "keyUsage=critical,digitalSignature" \
      -addext "extendedKeyUsage=critical,codeSigning" 2>/dev/null
    pass="$(/usr/bin/openssl rand -hex 16)"
    /usr/bin/openssl pkcs12 -export -inkey "$tmp/key.pem" -in "$tmp/cert.pem" -name "$identity_name" \
      -out "$tmp/id.p12" -passout "pass:$pass"
    security import "$tmp/id.p12" -k "$HOME/Library/Keychains/login.keychain-db" -P "$pass" -T /usr/bin/codesign >/dev/null
    rm -rf "$tmp"
    note "Created \"$identity_name\" in your login keychain."
  fi
else
  note "Signing identity \"$identity_name\" is already set up."
fi

# ---------------------------------------------------------------- 4. build
step "Building Doppel"
"$root/scripts/build.sh" --install 2>&1 | grep -v "replacing existing signature" | sed 's/^/    /'

if [[ $write_config -eq 1 ]]; then
  args=(--init --icons "$icons")
  [[ -n "$claude" ]] && args+=(--claude "$claude")
  [[ -n "$codex" ]] && args+=(--codex "$codex")
  [[ $force -eq 1 ]] && args+=(--force)
  "$bin" "${args[@]}" | sed 's/^/    /'
else
  "$bin" --icons "$icons" >/dev/null
fi

if [[ "$icons" != "off" ]]; then
  step "Building the account copies"
  note "macOS may ask for your login password once per copy, for the app's \"Safe Storage\" item."
  note "Click Always Allow."
  "$bin" --build-copies 2>&1 | sed 's/^/    /' || warn "Some copies failed; those accounts open the plain app. See ~/Library/Logs/Doppel."
fi

# ---------------------------------------------------------------- 5. start
step "Starting Doppel"
open "$app" --args --background
note "Doppel is in your menu bar. Accounts open with control-option-1, 2, 3…"
echo
"$bin" --status | sed 's/^/    /'

if [[ $yes -eq 0 ]]; then
  step "Permissions"
  note "Allow Doppel under Accessibility so switching always brings the right window forward."
  if yesno "Open System Settings > Privacy & Security > Accessibility now?" y; then
    open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
  fi
fi

if [[ $signin -eq 1 && $yes -eq 0 ]]; then
  step "Sign in"
  note "Each account opens in its own window. Sign in there, then come back and press Enter."
  while IFS=$'\t' read -r id name; do
    if yesno "Open $name now?" y; then
      "$bin" --open "$id" || true
      read -r -p "    Press Enter when $name is signed in… " _ </dev/tty || true
    fi
  done < <("$bin" --list)
fi

step "Done"
note "Edit accounts any time: $config (then choose Reload accounts in the menu)."
note "Undo everything: ./uninstall.sh"
