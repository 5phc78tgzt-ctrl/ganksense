#!/usr/bin/env bash
# Exercise only a disposable home, with no access to the user's preferences or applications.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$(mktemp -d)"
trap 'rm -rf -- "$root"' EXIT
export HOME="$root/Home" GANKSENSE_DIR="$root/My Apps" FIXTURE="$root"
id="app.ganksense.ganksense"
app="$GANKSENSE_DIR/ganksense.app"
support="$HOME/Library/Application Support/ganksense"
mkdir -p "$root/bin" "$support" "$HOME/Library/Preferences/ByHost" "$HOME/Library/Caches/$id" \
  "$HOME/Library/Caches/ganksense" "$HOME/Library/Saved Application State/$id.savedState" \
  "$root/temp/ganksense-demo-00000000-0000-0000-0000-000000000001" "$root/cache/$id" "$app/Contents/MacOS"
touch "$support/records.json" "$HOME/Library/Preferences/ByHost/$id.test.plist" "$HOME/Library/Caches/untouched"
printf '#!/bin/sh\necho Darwin\n' > "$root/bin/uname"
printf '#!/bin/sh\nexit 1\n' > "$root/bin/pgrep"
printf '#!/bin/sh\nexit 0\n' > "$root/bin/defaults"
cp "$root/bin/defaults" "$root/bin/codesign"
printf '#!/bin/sh\nif [ "$1" = DARWIN_USER_CACHE_DIR ]; then echo "$FIXTURE/cache"; else echo "$FIXTURE/temp"; fi\n' > "$root/bin/getconf"
printf '#!/bin/sh\nif [ "$2" = CFBundleIdentifier ]; then echo app.ganksense.ganksense; else echo true; fi\n' > "$root/bin/plutil"
printf '#!/bin/sh\n[ "$1" = --prepare-uninstall ] && touch "$FIXTURE/prepared"\n' > "$app/Contents/MacOS/ganksense"
chmod +x "$app/Contents/MacOS/ganksense" "$root/bin/"*
export PATH="$root/bin:$PATH"
bash scripts/uninstall.sh
[ -f "$root/prepared" ] && [ ! -e "$app" ] && [ -f "$support/records.json" ] || exit 1
ln -s "$support" "$app"
if bash scripts/uninstall.sh --purge; then exit 1; fi
[ -L "$app" ] && [ -f "$support/records.json" ] || exit 1
unlink "$app"
bash scripts/uninstall.sh --purge
bash scripts/uninstall.sh --purge
[ -f "$HOME/Library/Caches/untouched" ]
[ -z "$(find "$HOME" "$root/temp" "$root/cache" \( -name "$id*" -o -name "ganksense*" \) -print)" ]
echo "Verified app removal, symlink rejection and repeatable data purge."
