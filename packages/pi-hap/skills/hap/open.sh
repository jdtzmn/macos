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

# Redraws only when the file or pane width changes, so the pane does not flash.
rex split -b "$REX_BLOCK" --split=right --ratio 40 --focus=false --label HAP --json -- \
  sh -c 'last=; while :; do now="$(stat -f "%m %z" "$0") $(tput cols)"; [ "$now" != "$last" ] && { last=$now; clear; glowm -no-pager "$0"; }; sleep 1; done' "$pad" |
  jq -er '.block_ids[0]' > "$pane_file"
echo "$pad"
