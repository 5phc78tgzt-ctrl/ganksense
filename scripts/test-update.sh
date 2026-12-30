#!/usr/bin/env bash
# Simulate a failed final rename and check the previous copy survives, using only disposable files.
set -euo pipefail
cd "$(dirname "$0")/.."
root="$(mktemp -d)"
trap 'rm -rf -- "$root"' EXIT
export HOME="$root/Home" GANKSENSE_DIR="$root/My Apps" TMPDIR="$root/tmp" GANKSENSE_NO_OPEN=1
export GANKSENSE_ZIP="$root/build.zip"
app="$GANKSENSE_DIR/ganksense.app"
mkdir -p "$HOME" "$TMPDIR" "$root/bin" "$app/Contents" "$app.new"
touch "$app/old" "$app.new/unrelated"
echo app.ganksense.ganksense > "$app/Contents/Info.plist"
echo fixture > "$GANKSENSE_ZIP"
shasum -a 256 "$GANKSENSE_ZIP" > "$GANKSENSE_ZIP.sha256"
printf '#!/bin/sh\nif [ "$1" = -m ]; then echo arm64; else echo Darwin; fi\n' > "$root/bin/uname"
printf '#!/bin/sh\necho 26.0\n' > "$root/bin/sw_vers"
printf '#!/bin/sh\nexit 1\n' > "$root/bin/pgrep"
printf '#!/bin/sh\nexit 0\n' > "$root/bin/codesign"
printf '#!/bin/sh\ncat "$6"\n' > "$root/bin/plutil"
cat > "$root/bin/ditto" <<'STUB'
#!/bin/bash
if [ "$1" = -x ]; then
  mkdir -p "$4/ganksense.app/Contents"
  echo app.ganksense.ganksense > "$4/ganksense.app/Contents/Info.plist"
  touch "$4/ganksense.app/new"
else
  cp -R "$1" "$2"
fi
STUB
cat > "$root/bin/mv" <<'STUB'
#!/bin/bash
if [[ "${FAIL_MOVE:-0}" == 1 && "$1" == */new.app ]]; then exit 31; fi
/bin/mv "$@"
STUB
chmod +x "$root/bin/"*
export PATH="$root/bin:$PATH"
if FAIL_MOVE=1 bash scripts/install.sh; then exit 1; fi
[ -f "$app/old" ]
bash scripts/install.sh
[ -f "$app/new" ] && [ ! -e "$app/old" ] && [ -f "$app.new/unrelated" ] || exit 1
echo different.id > "$app/Contents/Info.plist"
if bash scripts/install.sh; then exit 1; fi
[ "$(cat "$app/Contents/Info.plist")" = different.id ]
[ -z "$(find "$GANKSENSE_DIR" "$TMPDIR" -name '*app.ganksense.ganksense*' -print)" ]
echo "Verified recovery after a failed swap, successful update and unrelated file protection."
