#!/bin/sh
# Exercises skills/hap/check.sh against a fake gh. Never touches GitHub or a real pad.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
check="$here/../skills/hap/check.sh"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/bin"

cat > "$work/bin/gh" <<'GH'
#!/bin/sh
case "$3" in
  */pull/1) echo '{"number":1,"state":"MERGED","isDraft":false,"reviewDecision":"","latestReviews":[],"comments":[]}' ;;
  */pull/2) echo '{"number":2,"state":"OPEN","isDraft":false,"reviewDecision":"","latestReviews":[{"state":"COMMENTED","submittedAt":"2099-01-01T00:00:00Z","author":{"login":"bob"}}],"comments":[]}' ;;
  */pull/3) echo '{"number":3,"state":"OPEN","isDraft":true,"reviewDecision":"CHANGES_REQUESTED","latestReviews":[],"comments":[]}' ;;
  */pull/4) echo '{"number":4,"state":"OPEN","isDraft":false,"reviewDecision":"","latestReviews":[],"comments":[]}' ;;
  *) exit 1 ;;
esac
GH
chmod +x "$work/bin/gh"
export PATH="$work/bin:$PATH"

fail() { echo "FAIL: $1" >&2; exit 1; }

# Merged, draft, and changes-requested PRs are STALE and block --ack.
cat > "$work/stale.md" <<'PAD'
### 1. [One (#1)](https://github.com/o/r/pull/1)
### 2. [Two (#2)](https://github.com/o/r/pull/2)
> **↳ 3. [Three (#3)](https://github.com/o/r/pull/3)**
PAD
set +e
out=$(sh "$check" --ack "$work/stale.md" 2>/dev/null); code=$?
set -e
[ "$code" = 3 ] || fail "expected exit 3 for a stale pad, got $code"
printf '%s\n' "$out" | grep -q '^STALE #1: merged' || fail "merged PR not flagged"
printf '%s\n' "$out" | grep -q '^STALE #3: back to draft' || fail "draft PR not flagged"
printf '%s\n' "$out" | grep -q '^STALE #3: changes requested' || fail "changes requested not flagged"
printf '%s\n' "$out" | grep -q '^CHECK #2: commented review by bob' || fail "new review not reported"
[ ! -e "$work/stale.md.ack" ] || fail "--ack must not stamp a stale pad"

# An open leader that is not an item, with no new activity, is clean and --ack stamps it.
cat > "$work/clean.md" <<'PAD'
### [Leader (#4)](https://github.com/o/r/pull/4)
PAD
out=$(sh "$check" --ack "$work/clean.md") || fail "clean pad should exit 0"
printf '%s\n' "$out" | grep -q 'Confirmed current' || fail "clean pad not confirmed"
[ -e "$work/clean.md.ack" ] || fail "--ack did not stamp a clean pad"

echo "ok"
