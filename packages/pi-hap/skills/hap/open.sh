#!/bin/sh
# Open this pane's hap pad, reusing the pad file and pane if they already exist. Prints the pad path.
set -eu
[ -n "${REX_BLOCK:-}" ] || { echo "hap: REX_BLOCK is not set; run inside a Rex terminal" >&2; exit 1; }

pad="${TMPDIR:-/tmp}/hap-${REX_BLOCK#block:}.md"
pane_file="$pad.pane"
[ -f "$pad" ] || printf '**Working**\n\nNothing needs you right now.\n' > "$pad"

if [ -f "$pane_file" ] && rex block inspect "$(cat "$pane_file")" >/dev/null 2>&1; then
  echo "$pad"
  exit 0
fi

mdd="$(command -v mdd)" || { echo "hap: mdd (mddog) is not installed" >&2; exit 1; }
# mdd reloads the pad itself whenever the file changes.
rex split -b "$REX_BLOCK" --split=right --ratio 40 --focus=false --label HAP --json -- \
  "$mdd" "$pad" |
  jq -er '.block_ids[0]' > "$pane_file"
echo "$pad"
