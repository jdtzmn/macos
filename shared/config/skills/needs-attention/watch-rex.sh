#!/usr/bin/env bash
# Poll Rex agent panes and exit as soon as one settles (any state but working)
# since the snapshot in STATE_FILE, printing the settled panes. A missing or
# empty STATE_FILE reports every settled pane, which is the initial sweep.
#
# Usage: watch-rex.sh STATE_FILE TARGET...
#   TARGET is a session (every tab in it) or SESSION:WINDOW (a window ID, ID
#   suffix, or exact tab label).
# Output and STATE_FILE rows: block, state, updated_at, session, tab label (tab-separated).
set -euo pipefail

state_file=$1
shift
interval=${NEEDS_ATTENTION_INTERVAL:-30}

snapshot() {
  local target session window block label rec
  for target in "$@"; do
    session=${target%%:*}
    window=""
    [[ $target == *:* ]] && window=${target#*:}
    rex window ls -s "$session" --json | jq -r --arg s "$session" --arg w "$window" '
      .windows[]
      | select($w == "" or .label == $w or (.window_id | endswith($w)))
      | .label as $l | .layers[].blocks[] | [.block_id, $s, $l] | @tsv'
  done | while IFS=$'\t' read -r block session label; do
    [[ $block == "${REX_BLOCK:-}" ]] && continue
    # Panes with no agent report no records; skip them.
    rec=$(rex block call -s "$session" -b "$block" program_status 2>/dev/null |
      jq -r '.records[0] // empty | [.state, .updated_at] | @tsv') || continue
    if [[ -n $rec ]]; then printf '%s\t%s\t%s\t%s\n' "$block" "$rec" "$session" "$label"; fi
  done | sort
}

touch "$state_file"
while :; do
  now=$(snapshot "$@")
  [[ -n $now ]] && now+=$'\n'
  settled=$(comm -13 <(sort "$state_file") <(printf '%s' "$now") | awk -F'\t' '$2 != "working"')
  printf '%s' "$now" >"$state_file"
  if [[ -n $settled ]]; then
    printf '%s\n' "$settled"
    exit 0
  fi
  sleep "$interval"
done
