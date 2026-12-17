#!/bin/sh
# Compare this pane's hap pad with live pull request state, or confirm it is current.
#   check.sh [pad]          report how old the pad is and what no longer matches GitHub
#   check.sh --ack [pad]    also stamp "checked, still accurate" (refused while the pad is wrong)
# Prints STALE/CHECK lines for problems; exit 3 when a STALE line was printed, else 0.
set -eu

ack=0
if [ "${1:-}" = "--ack" ]; then ack=1; shift; fi
pad="${1:-}"
if [ -z "$pad" ]; then
  [ -n "${REX_BLOCK:-}" ] || { echo "hap: REX_BLOCK is not set; pass the pad path" >&2; exit 1; }
  pad="${TMPDIR:-/tmp}/hap-${REX_BLOCK#block:}.md"
fi
[ -f "$pad" ] || { echo "hap: no pad at $pad; run open.sh first" >&2; exit 1; }
stamp="$pad.ack"

mtime() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }
clock() { date -r "$1" +%H:%M 2>/dev/null || date -d "@$1" +%H:%M; }
age() {
  mins=$((($(date +%s) - $1) / 60))
  if [ "$mins" -lt 1 ]; then echo "just now"
  elif [ "$mins" -lt 60 ]; then echo "${mins}m ago"
  else echo "$((mins / 60))h $((mins % 60))m ago"; fi
}

written=$(mtime "$pad")
confirmed=$written
if [ -f "$stamp" ]; then
  stamped=$(mtime "$stamp")
  [ "$stamped" -le "$confirmed" ] || confirmed=$stamped
fi

# One gh call per PR on the pad, in parallel. A PR is "numbered" when it has its own entry
# (as opposed to an unnumbered leader title, which only has to still be open).
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
i=0
for url in $(grep -oE 'https://github\.com/[^/ )]+/[^/ )]+/pull/[0-9]+' "$pad" | sort -u); do
  i=$((i + 1))
  numbered=false
  grep -F "$url" "$pad" | grep -Eq '^(### |> \*\*↳ )[0-9]+\. ' && numbered=true
  (
    out=$(gh pr view "$url" --json number,state,isDraft,reviewDecision,latestReviews,comments 2>/dev/null) ||
      { echo "NOTE $url: could not read from GitHub" > "$tmp/$i"; exit 0; }
    printf '%s' "$out" | jq -r --argjson since "$confirmed" --argjson numbered "$numbered" '
      def secs: (. // "") | try fromdateiso8601 catch 0;
      "#\(.number)" as $pr
      | (if .state != "OPEN" then "STALE \($pr): \(.state | ascii_downcase), but still on the pad" else empty end),
        (if $numbered and .isDraft then "STALE \($pr): back to draft, but listed as ready" else empty end),
        (if $numbered and .reviewDecision == "CHANGES_REQUESTED" then "STALE \($pr): changes requested, but listed as ready" else empty end),
        (.latestReviews[]? | select((.submittedAt | secs) > $since)
          | "CHECK \($pr): \(.state | ascii_downcase) review by \(.author.login // "someone") since the pad was last confirmed"),
        (.comments[]? | select((.createdAt | secs) > $since)
          | "CHECK \($pr): comment by \(.author.login // "someone") since the pad was last confirmed")
    ' > "$tmp/$i" 2>/dev/null || true
  ) &
done
wait

echo "hap pad: $pad"
echo "rewritten $(clock "$written") ($(age "$written")); last confirmed current $(clock "$confirmed") ($(age "$confirmed"))"
report=$(cat "$tmp"/* 2>/dev/null | sort -u || true)
[ -z "$report" ] || echo "$report"

if printf '%s\n' "$report" | grep -q '^STALE '; then
  echo "The pad no longer matches reality: rewrite it (whole file) instead of confirming." >&2
  exit 3
fi
if [ "$ack" = 1 ]; then
  touch "$stamp"
  echo "Confirmed current at $(clock "$(date +%s)")."
fi
