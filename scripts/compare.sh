#!/usr/bin/env bash
# Compare marp.mbt with the reference marp-cli (installed in .repos/node-ref).
# Usage: scripts/compare.sh [fixture.md ...]   (default: tests/fixtures/*.md)
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
MARP_REF="$ROOT/.repos/node-ref/node_modules/.bin/marp"
export PATH="$HOME/.local/node/bin:$HOME/.moon/bin:$PATH"
export LANG=en_US.UTF-8 LC_ALL= LC_MESSAGES= LANGUAGE=
OUT="${OUT:-$ROOT/_build/compare}"
mkdir -p "$OUT"
(cd "$ROOT" && moon build --target native --release src >/dev/null) || exit 1
MBT="$ROOT/_build/native/release/build/bobzhang/marp.mbt/marp.mbt.exe"
normalize() {
  python3 "$ROOT/scripts/normalize.py" "$1"
}
status=0
files=("$@"); [ ${#files[@]} -eq 0 ] && files=("$ROOT"/tests/fixtures/*.md)
for f in "${files[@]}"; do
  name="$(basename "$f" .md)"
  for mode in bare bespoke notes; do
    case $mode in
      notes) args=(--notes); ext=txt ;;
      *) args=(--template "$mode"); ext=html ;;
    esac
    rm -f "$OUT/$name.$mode.ref.$ext" "$OUT/$name.$mode.mbt.$ext"
    "$MARP_REF" --no-config-file "${args[@]}" "$f" -o "$OUT/$name.$mode.ref.$ext" </dev/null >/dev/null 2>&1
    "$MBT" --no-config-file "${args[@]}" "$f" -o "$OUT/$name.$mode.mbt.$ext" </dev/null >/dev/null 2>&1
    if [ ! -e "$OUT/$name.$mode.ref.$ext" ]; then
      echo "SKIP  $name ($mode): reference produced no output"; continue
    fi
    if cmp -s <(normalize "$OUT/$name.$mode.ref.$ext") <(normalize "$OUT/$name.$mode.mbt.$ext"); then
      echo "SAME  $name ($mode)"
    else
      echo "DIFF  $name ($mode)"; status=1
    fi
  done
done
exit $status
