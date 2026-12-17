#!/bin/bash
# Remove Doppel. Your chats and sign-ins stay where they are: each account's data folder is
# listed at the end, so you can keep using it or delete it yourself.
set -euo pipefail

config="$HOME/.config/doppel/config.json"
support="$HOME/Library/Application Support/Doppel"
lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

pkill -x Doppel 2>/dev/null || true

if [[ -f "$config" ]]; then
  echo "Account data folders (not removed):"
  sed -En 's/.*"(userDataDir|CLAUDE_CONFIG_DIR|CODEX_HOME)" *: *"([^"]*)".*/  \2/p' "$config" | sort -u
fi

# App copies and rollback clones go to the Trash, so nothing is lost by accident.
for dir in "$support/Copies" "$support/Rollback"; do
  [[ -d "$dir" ]] || continue
  for a in "$dir"/*.app; do
    [[ -e "$a" ]] || continue
    "$lsregister" -u "$a" 2>/dev/null || true
    osascript -e "tell application \"Finder\" to delete POSIX file \"$a\"" >/dev/null
  done
done

rm -rf "$HOME/Applications/Doppel.app" "$HOME/Library/Logs/Doppel"
defaults delete app.doppel.Doppel >/dev/null 2>&1 || true

read -r -p "Also remove your Doppel accounts list ($config)? [y/N] " a </dev/tty || a=n
[[ "$a" =~ ^[Yy] ]] && rm -rf "$HOME/.config/doppel"

if security find-identity -p codesigning 2>/dev/null | grep -q '"Doppel Local Signing"'; then
  read -r -p "Also remove the \"Doppel Local Signing\" identity from your login keychain? [y/N] " a </dev/tty || a=n
  [[ "$a" =~ ^[Yy] ]] && security delete-identity -c "Doppel Local Signing" >/dev/null && echo "Removed the signing identity."
fi
echo "Doppel is removed."
