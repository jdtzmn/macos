#!/usr/bin/env bash
# Tests for setup-async.sh against a stub installer (never runs setup.sh).
# Usage: bash tests/test_setup_async.sh
set -uo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SUT="$REPO_DIR/setup-async.sh"
WORK="$(mktemp -d)"
FAILURES=0

export XDG_STATE_HOME="$WORK/state"
export STUB_DIR="$WORK/stub"
export DOTFILES_SETUP_INSTALLER="$WORK/stub-installer.sh"
STATE_DIR="$XDG_STATE_HOME/dotfiles-setup"
mkdir -p "$STUB_DIR"

# The stub records each start, then waits for $STUB_DIR/release and exits
# with the code stored in $STUB_DIR/exit (default 0).
cat >"$DOTFILES_SETUP_INSTALLER" <<'EOF'
#!/usr/bin/env bash
echo start >>"$STUB_DIR/starts"
echo "stub: started"
while [ ! -e "$STUB_DIR/release" ]; do sleep 0.1; done
echo "stub: finishing"
exit "$(cat "$STUB_DIR/exit" 2>/dev/null || echo 0)"
EOF
chmod +x "$DOTFILES_SETUP_INSTALLER"

cleanup() {
	touch "$STUB_DIR/release"
	sleep 0.5
	rm -rf "$WORK"
}
trap cleanup EXIT

check() {
	local name=$1 expected=$2 actual=$3
	if [ "$expected" = "$actual" ]; then
		echo "ok   - $name"
	else
		echo "FAIL - $name: expected '$expected', got '$actual'"
		FAILURES=$((FAILURES + 1))
	fi
}

check_contains() {
	local name=$1 needle=$2 haystack=$3
	case "$haystack" in
	*"$needle"*) echo "ok   - $name" ;;
	*)
		echo "FAIL - $name: output lacks '$needle':"
		printf '%s\n' "$haystack" | sed 's/^/       /'
		FAILURES=$((FAILURES + 1))
		;;
	esac
}

status_code() {
	"$SUT" status >/dev/null 2>&1
	echo $?
}

field() { sed -n "s/^$1=//p" "$STATE_DIR/status"; }

starts() { wc -l <"$STUB_DIR/starts" 2>/dev/null | tr -d ' ' || echo 0; }

reset_run() {
	touch "$STUB_DIR/release"
	"$SUT" wait --timeout 10 >/dev/null 2>&1
	rm -f "$STUB_DIR/release" "$STUB_DIR/exit" "$STUB_DIR/starts"
}

wait_gone() {
	local pid=$1 _
	for _ in $(seq 1 50); do
		kill -0 "$pid" 2>/dev/null || return 0
		sleep 0.1
	done
	return 1
}

echo "# never started"
out="$("$SUT" status)"
check "status exit code before any run" 3 $?
check_contains "status says never started" "never started" "$out"

echo "# start, duplicate start, success"
t0=$(date +%s)
out="$("$SUT")"
rc=$?
check "start exits 0" 0 "$rc"
check "start returns quickly" 1 $(($(date +%s) - t0 <= 3))
check_contains "start reports the log" "log: $STATE_DIR/setup.log" "$out"
check "status while running" 2 "$(status_code)"
check_contains "status says running" "running (pid" "$("$SUT" status)"
out="$("$SUT" start)"
check "duplicate start exits 0" 0 $?
check_contains "duplicate start says already running" "already running" "$out"
sleep 0.5
check "only one installer started" 1 "$(starts)"
out="$("$SUT" wait --timeout 1)"
check "wait --timeout while running" 2 $?
check_contains "wait reports timeout" "timed out" "$out"
touch "$STUB_DIR/release"
out="$("$SUT" wait --timeout 20)"
check "wait after success" 0 $?
check_contains "wait reports success" "succeeded" "$out"
check_contains "status tails the log" "stub: finishing" "$out"
check "status after success" 0 "$(status_code)"
check "pid file removed" no "$([ -e "$STATE_DIR/pid" ] && echo yes || echo no)"
reset_run

echo "# failure exit code"
echo 7 >"$STUB_DIR/exit"
"$SUT" >/dev/null
touch "$STUB_DIR/release"
out="$("$SUT" wait --timeout 20)"
check "wait after failure" 1 $?
check_contains "status reports exit code" "failed (exit code 7)" "$out"
check "status after failure" 1 "$(status_code)"
check "previous log kept" yes "$([ -s "$STATE_DIR/setup.log.prev" ] && echo yes || echo no)"
reset_run

echo "# SIGHUP to the wrapper is ignored"
"$SUT" >/dev/null
wrapper=$(field pid)
kill -HUP "$wrapper"
sleep 0.5
check "still running after SIGHUP" 2 "$(status_code)"
reset_run

echo "# SIGTERM to the wrapper records an interrupted failure"
"$SUT" >/dev/null
wrapper=$(field pid)
child=$(field child_pid)
kill -TERM "$wrapper"
wait_gone "$wrapper"
out="$("$SUT" status)"
check "status after SIGTERM" 1 $?
check_contains "status names the signal" "interrupted by signal" "$out"
check "installer stopped with the wrapper" 0 "$(wait_gone "$child" && echo 0 || echo 1)"
reset_run

echo "# killed run (stale pid)"
"$SUT" >/dev/null
wrapper=$(field pid)
child=$(field child_pid)
kill -KILL "$wrapper"
wait_gone "$wrapper"
out="$("$SUT" status)"
check "orphaned installer still counts as running" 2 $?
check_contains "status explains the orphan" "without its wrapper" "$out"
out="$("$SUT" start)"
check_contains "start refuses while the orphan runs" "not starting another" "$out"
kill -KILL "$child"
wait_gone "$child"
out="$("$SUT" status)"
check "status with stale pid and no processes" 1 $?
check_contains "status reports interruption" "interrupted" "$out"
rm -f "$STUB_DIR/starts"
"$SUT" >/dev/null
check "start works again after a stale run" 2 "$(status_code)"
reset_run

echo "# concurrent starts are single-flight"
for _ in 1 2 3 4 5; do "$SUT" >/dev/null 2>&1 & done
wait
sleep 0.5
check "one installer for five concurrent starts" 1 "$(starts)"
reset_run

if [ "$FAILURES" -eq 0 ]; then
	echo "all tests passed"
else
	echo "$FAILURES test(s) failed"
	exit 1
fi
