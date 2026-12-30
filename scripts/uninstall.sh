#!/usr/bin/env bash
# Only --purge deletes user data. All installations with the same app identity share the data.
set -euo pipefail

APP="ganksense.app"
BUNDLE_ID="app.ganksense.ganksense"

fail() { printf 'Uninstall stopped. %s\n' "$*" >&2; exit 1; }
running() { pgrep -u "$UID" -f '/ganksense\.app/Contents/MacOS/ganksense( |$)' >/dev/null; }
quit_app() {
  if running; then
    osascript -e "tell application id \"$BUNDLE_ID\" to quit" >/dev/null 2>&1 || true
    for _ in {1..20}; do running || return 0; sleep 0.3; done
    fail "Quit ganksense and run the uninstaller again."
  fi
}

remove_owned() {
  local path="$1"
  if [ -e "$path" ] || [ -L "$path" ]; then
    rm -rf -- "$path" || fail "Could not remove $path"
    if [ -e "$path" ] || [ -L "$path" ]; then fail "Still present at $path"; fi
    printf 'Removed %s\n' "$path"
  fi
}

purge_data() {
  local lib="$HOME/Library" path cache temp
  # Ask cfprefsd to discard its cached preferences before removing any on-disk files.
  defaults delete "$BUNDLE_ID" >/dev/null 2>&1 || true
  defaults -currentHost delete "$BUNDLE_ID" >/dev/null 2>&1 || true
  for path in \
    "$lib/Application Support/ganksense" "$lib/Caches/ganksense" "$lib/Caches/$BUNDLE_ID" \
    "$lib/Preferences/$BUNDLE_ID.plist" "$lib/Preferences/ByHost/$BUNDLE_ID".*.plist \
    "$lib/Saved Application State/$BUNDLE_ID.savedState" "$lib/HTTPStorages/$BUNDLE_ID" \
    "$lib/HTTPStorages/$BUNDLE_ID.binarycookies" "$lib/Cookies/$BUNDLE_ID.binarycookies" \
    "$lib/WebKit/$BUNDLE_ID" "$lib/Logs/$BUNDLE_ID" "$lib/Application Scripts/$BUNDLE_ID"; do
    remove_owned "$path"
  done
  cache="$(getconf DARWIN_USER_CACHE_DIR 2>/dev/null || true)"
  if [[ "$cache" = /* && "$cache" != / ]]; then remove_owned "$cache/$BUNDLE_ID"; fi
  temp="$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null || true)"
  if [[ "$temp" = /* && "$temp" != / ]]; then
    remove_owned "$temp/$BUNDLE_ID"
    # The cache uses this fallback when the standard Caches location is unavailable.
    if [ -d "$temp/ganksense" ] && [ ! -L "$temp/ganksense" ]; then
      for path in ddragon opgg icons tft-catalog-v1.json tft-catalog-v2.json tft-meta-v1.json tft-art; do remove_owned "$temp/ganksense/$path"; done
      rmdir "$temp/ganksense" 2>/dev/null || true
    fi
    local demo_pattern='^ganksense-(demo|popover-preview)-[0-9A-Fa-f]{8}-([0-9A-Fa-f]{4}-){3}[0-9A-Fa-f]{12}$'
    for path in "$temp/ganksense-demo-"* "$temp/ganksense-popover-preview-"*; do
      if [[ "${path##*/}" =~ $demo_pattern ]]; then remove_owned "$path"; fi
    done
  fi
  printf 'Removed shared ganksense settings, history, notes and caches for this macOS user.\n'
}

main() {
  [ "$(uname -s)" = Darwin ] || fail "macOS is required."
  [[ "$HOME" = /* && "$HOME" != / && -d "$HOME" ]] || fail "Invalid home directory."
  local purge=0 dir app actual
  if [ "$#" = 1 ] && [ "$1" = --purge ]; then purge=1
  elif [ "$#" != 0 ]; then fail "Use --purge for a clean uninstall, or no arguments to keep data."
  fi
  local dirs=(/Applications "$HOME/Applications")
  if [ -n "$GANKSENSE_DIR" ]; then dirs=("$GANKSENSE_DIR"); fi
  for dir in "${dirs[@]}"; do
    [[ "$dir" = /* && "$dir" != / ]] || fail "Invalid application directory."
    app="$dir/$APP"
    if [ ! -e "$app" ] && [ ! -L "$app" ]; then continue; fi
    [ -d "$app" ] && [ ! -L "$app" ] || fail "Not a regular app bundle at $app"
    actual="$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist")" || fail "Cannot identify $app"
    [ "$actual" = "$BUNDLE_ID" ] || fail "Refusing to remove a different app at $app"
    codesign --verify --deep --strict "$app" || fail "Cannot verify the installed app."
  done
  quit_app
  for dir in "${dirs[@]}"; do
    app="$dir/$APP"
    [ -d "$app" ] || continue
    # Older builds ignore the option and would launch the app instead.
    if [ "$(plutil -extract GankSenseSupportsUninstall raw -o - "$app/Contents/Info.plist" 2>/dev/null || true)" = true ]; then
      "$app/Contents/MacOS/ganksense" --prepare-uninstall || fail "Could not unregister the login item. Turn off Launch at login and retry."
    else
      printf 'Older build detected. Check Login Items and Notifications in System Settings.\n' >&2
    fi
    remove_owned "$app"
  done
  if [ "$purge" = 1 ]; then
    purge_data
  else
    printf 'Kept your settings and game history. Use --purge to erase shared ganksense data.\n'
  fi
}

: "${GANKSENSE_DIR:=}"
main "$@"
