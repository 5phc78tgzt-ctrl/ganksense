#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

# The timeout tests use wall-clock deadlines. On a shared macOS runner other
# suites can starve the timeout task. Keep explicit test options and local runs unchanged.
if [[ "${GITHUB_ACTIONS:-}" == true && $# -eq 0 ]]; then
  set -- --no-parallel
fi

DEV="$(xcode-select -p 2>/dev/null || true)"
if [[ "$DEV" == *.app/* ]]; then
  # full xcode finds swift testing by default.
  exec swift test "$@"
fi

F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
L=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
exec swift test "$@" -Xswiftc -F -Xswiftc "$F" -Xlinker -F -Xlinker "$F" \
  -Xlinker -rpath -Xlinker "$F" -Xlinker -rpath -Xlinker "$L"
