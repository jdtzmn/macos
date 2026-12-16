#!/usr/bin/env bash
# Non-blocking wrapper around setup.sh for dotfiles hooks with a time limit
# (devpod, Codespaces-style dotfiles installers, boot-time setup on a remote
# dev VM). It starts the full install in the background, detached from the
# hook, and returns at once; the install keeps running after the hook exits.
#
# Usage:
#   setup-async.sh [start]            start setup.sh in the background (what a hook runs)
#   setup-async.sh status             report the latest run
#   setup-async.sh wait [--timeout N] block until the run finishes (N seconds, default: no limit)
#
# `start` is single-flight: if an install is already running it says so and
# exits 0. Starting again after a run has finished re-runs setup.sh (it is
# idempotent); the previous log is kept as setup.log.prev.
#
# Exit codes of `status` and `wait`:
#   0 = succeeded, 1 = failed (or interrupted), 2 = still running
#   (`wait`: also on timeout), 3 = never started
#
# State lives in ${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles-setup/:
#   status     key=value lines, replaced atomically; the detached wrapper
#              writes the final result after setup.sh exits, so a killed
#              run still leaves a "running" record that `status` reports as
#              interrupted once its processes are gone
#   setup.log  combined output of the run (setup.log.prev: the run before)
#   pid        pid of the detached wrapper while it runs
#
# DOTFILES_SETUP_INSTALLER overrides the script to run (default: setup.sh next
# to this file); the tests use it to substitute a stub.
#
# Caveat: setup.sh runs `home-manager switch -b backup`, which moves existing
# dotfiles such as ~/.bashrc and ~/.profile to *.backup and replaces them with
# read-only symlinks into the Nix store. Anything that runs after this script
# returns (later hooks, provisioning steps) may race with that switch: an edit
# made before the switch ends up in the .backup copy, and one made after it
# fails on the read-only file. Run `setup-async.sh wait` first if a later step
# needs to modify those files, or put such changes in this repo instead.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SELF="$SCRIPT_DIR/$(basename "${BASH_SOURCE[0]}")"
INSTALLER="${DOTFILES_SETUP_INSTALLER:-$SCRIPT_DIR/setup.sh}"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles-setup"
STATUS_FILE="$STATE_DIR/status"
LOG_FILE="$STATE_DIR/setup.log"
PID_FILE="$STATE_DIR/pid"
LOCK_DIR="$STATE_DIR/start.lock"
TAIL_LINES=10

# Status fields, filled in by read_status.
S_STATE="" S_RUN_ID="" S_PID="" S_CHILD_PID="" S_EXIT_CODE="" S_REASON=""
S_STARTED_AT="" S_ENDED_AT="" S_INSTALLER="" S_LOG=""

die() {
	echo "setup-async: $*" >&2
	exit 1
}

now() { date +%s; }

fmt_time() {
	date -d "@$1" '+%Y-%m-%d %H:%M:%S %Z' 2>/dev/null || date -r "$1" '+%Y-%m-%d %H:%M:%S %Z'
}

fmt_duration() {
	local s=$1
	if [ "$s" -ge 3600 ]; then
		printf '%dh%02dm%02ds' $((s / 3600)) $((s % 3600 / 60)) $((s % 60))
	elif [ "$s" -ge 60 ]; then
		printf '%dm%02ds' $((s / 60)) $((s % 60))
	else
		printf '%ds' "$s"
	fi
}

# pid_alive PID [PATTERN]: the process exists and, when ps is available, its
# command line contains PATTERN (guards against pid reuse after a reboot).
pid_alive() {
	local pid=$1 pattern=${2:-}
	case "$pid" in '' | *[!0-9]*) return 1 ;; esac
	kill -0 "$pid" 2>/dev/null || return 1
	if [ -n "$pattern" ] && command -v ps >/dev/null 2>&1; then
		local cmd
		cmd="$(ps -p "$pid" -o command= 2>/dev/null)" || return 0
		[ -z "$cmd" ] && return 0
		case "$cmd" in *"$pattern"*) return 0 ;; *) return 1 ;; esac
	fi
	return 0
}

read_status() {
	S_STATE="" S_RUN_ID="" S_PID="" S_CHILD_PID="" S_EXIT_CODE="" S_REASON=""
	S_STARTED_AT="" S_ENDED_AT="" S_INSTALLER="" S_LOG=""
	[ -f "$STATUS_FILE" ] || return 1
	local key value
	while IFS='=' read -r key value; do
		case "$key" in
		state) S_STATE=$value ;;
		run_id) S_RUN_ID=$value ;;
		pid) S_PID=$value ;;
		child_pid) S_CHILD_PID=$value ;;
		exit_code) S_EXIT_CODE=$value ;;
		reason) S_REASON=$value ;;
		started_at) S_STARTED_AT=$value ;;
		ended_at) S_ENDED_AT=$value ;;
		installer) S_INSTALLER=$value ;;
		log) S_LOG=$value ;;
		esac
	done <"$STATUS_FILE"
	return 0
}

# write_status key=value...: atomically replace the status file.
write_status() {
	local tmp="$STATUS_FILE.tmp.$$"
	printf '%s\n' "$@" >"$tmp" && mv -f "$tmp" "$STATUS_FILE"
}

wrapper_alive() { pid_alive "$S_PID" "__run"; }
child_alive() { pid_alive "$S_CHILD_PID" "$(basename "${S_INSTALLER:-$INSTALLER}")"; }

# Effective state of the latest run: none | running | orphaned | succeeded |
# failed | interrupted. "orphaned" means the wrapper died but setup.sh is still
# running, so no final status will be recorded.
current_state() {
	read_status || {
		echo none
		return
	}
	case "$S_STATE" in
	running)
		if wrapper_alive; then
			echo running
		elif child_alive; then
			echo orphaned
		else
			echo interrupted
		fi
		;;
	succeeded | failed) echo "$S_STATE" ;;
	*) echo interrupted ;;
	esac
}

acquire_start_lock() {
	local tries=0 owner
	while ! mkdir "$LOCK_DIR" 2>/dev/null; do
		owner="$(cat "$LOCK_DIR/owner" 2>/dev/null || true)"
		if [ -n "$owner" ] && ! kill -0 "$owner" 2>/dev/null; then
			rm -rf "$LOCK_DIR"
			continue
		fi
		tries=$((tries + 1))
		if [ "$tries" -ge 75 ]; then
			return 1
		fi
		sleep 0.2
	done
	echo $$ >"$LOCK_DIR/owner"
	trap 'rm -rf "$LOCK_DIR"' EXIT
}

# Run "$@" detached: new session where possible, SIGHUP ignored, stdin from
# /dev/null, output appended to the log.
launch_detached() {
	if command -v setsid >/dev/null 2>&1; then
		nohup setsid "$@" </dev/null >>"$LOG_FILE" 2>&1 &
	elif command -v perl >/dev/null 2>&1; then
		nohup perl -MPOSIX -e 'POSIX::setsid(); exec @ARGV or die "exec: $!\n"' "$@" </dev/null >>"$LOG_FILE" 2>&1 &
	else
		nohup "$@" </dev/null >>"$LOG_FILE" 2>&1 &
	fi
	disown 2>/dev/null || true
}

cmd_start() {
	[ -f "$INSTALLER" ] || die "installer not found: $INSTALLER"
	mkdir -p "$STATE_DIR" || die "cannot create $STATE_DIR"

	if ! acquire_start_lock; then
		echo "setup-async: another start is in progress; check: $SELF status"
		exit 0
	fi

	local state
	state="$(current_state)"
	read_status
	case "$state" in
	running)
		echo "setup-async: already running (pid $S_PID, started $(fmt_time "$S_STARTED_AT")); log: $LOG_FILE"
		exit 0
		;;
	orphaned)
		echo "setup-async: a previous install is still running without its wrapper (pid $S_CHILD_PID); not starting another"
		exit 0
		;;
	esac

	[ -f "$LOG_FILE" ] && mv -f "$LOG_FILE" "$LOG_FILE.prev"
	: >"$LOG_FILE"

	local run_id
	run_id="$(now)-$$"
	DOTFILES_SETUP_RUN_ID="$run_id" DOTFILES_SETUP_INSTALLER="$INSTALLER" \
		launch_detached bash "$SELF" __run

	# Hold the start lock until the wrapper has registered itself, so a
	# concurrent start cannot slip in before the status says "running".
	local _
	for _ in $(seq 1 50); do
		if read_status && [ "$S_RUN_ID" = "$run_id" ]; then
			echo "setup-async: started $INSTALLER in the background (pid $S_PID)"
			echo "setup-async: log: $LOG_FILE"
			echo "setup-async: check: $SELF status"
			exit 0
		fi
		sleep 0.2
	done
	die "the background installer did not start; see $LOG_FILE"
}

# Internal: the detached wrapper. Runs the installer, then records the result.
cmd_run() {
	local run_id="${DOTFILES_SETUP_RUN_ID:?}" started child rc
	started="$(now)"
	echo $$ >"$PID_FILE.tmp.$$" && mv -f "$PID_FILE.tmp.$$" "$PID_FILE"

	echo "=== setup-async: $(fmt_time "$started"): running $INSTALLER (wrapper pid $$)"
	if [ -x "$INSTALLER" ]; then
		"$INSTALLER" &
	else
		bash "$INSTALLER" &
	fi
	child=$!

	finish() {
		local state=$1 code=$2 reason=$3 ended
		ended="$(now)"
		write_status "state=$state" "run_id=$run_id" "pid=$$" "child_pid=$child" \
			"exit_code=$code" "reason=$reason" "started_at=$started" "ended_at=$ended" \
			"installer=$INSTALLER" "log=$LOG_FILE"
		rm -f "$PID_FILE"
		echo "=== setup-async: $(fmt_time "$ended"): $state (exit $code${reason:+, $reason}) after $(fmt_duration $((ended - started)))"
	}
	# shellcheck disable=SC2329 # invoked from the traps below
	on_signal() {
		trap '' TERM INT HUP
		kill -TERM "$child" 2>/dev/null
		wait "$child" 2>/dev/null
		finish failed "$1" "interrupted by signal"
		exit "$1"
	}
	trap 'on_signal 143' TERM
	trap 'on_signal 130' INT
	trap 'on_signal 129' HUP

	write_status "state=running" "run_id=$run_id" "pid=$$" "child_pid=$child" \
		"started_at=$started" "installer=$INSTALLER" "log=$LOG_FILE"

	wait "$child"
	rc=$?
	trap - TERM INT HUP
	if [ "$rc" -eq 0 ]; then
		finish succeeded 0 ""
	else
		finish failed "$rc" ""
	fi
	exit "$rc"
}

# print_status STATE: human-readable report; returns the status exit code.
print_status() {
	local state=$1 end elapsed log
	log="${S_LOG:-$LOG_FILE}"
	case "$state" in
	none)
		echo "dotfiles setup: never started (no record in $STATE_DIR)"
		return 3
		;;
	running)
		elapsed=$(($(now) - S_STARTED_AT))
		echo "dotfiles setup: running (pid $S_PID, installer pid $S_CHILD_PID)"
		echo "  started: $(fmt_time "$S_STARTED_AT") ($(fmt_duration "$elapsed") ago)"
		;;
	orphaned)
		elapsed=$(($(now) - S_STARTED_AT))
		echo "dotfiles setup: running without its wrapper (wrapper pid $S_PID is gone; installer pid $S_CHILD_PID is still running, no final status will be recorded)"
		echo "  started: $(fmt_time "$S_STARTED_AT") ($(fmt_duration "$elapsed") ago)"
		;;
	succeeded | failed)
		end=$S_ENDED_AT
		if [ "$state" = succeeded ]; then
			echo "dotfiles setup: succeeded"
		else
			echo "dotfiles setup: failed (exit code $S_EXIT_CODE${S_REASON:+, $S_REASON})"
		fi
		echo "  started: $(fmt_time "$S_STARTED_AT")"
		echo "  ended:   $(fmt_time "$end") (took $(fmt_duration $((end - S_STARTED_AT))))"
		;;
	interrupted)
		echo "dotfiles setup: failed (interrupted: the run stopped without recording a result)"
		[ -n "$S_STARTED_AT" ] && echo "  started: $(fmt_time "$S_STARTED_AT")"
		;;
	esac
	echo "  log:     $log"
	if [ -s "$log" ]; then
		echo "  last $TAIL_LINES lines:"
		tail -n "$TAIL_LINES" "$log" | sed 's/^/    /'
	fi
	case "$state" in
	running | orphaned) return 2 ;;
	succeeded) return 0 ;;
	*) return 1 ;;
	esac
}

cmd_status() {
	local state
	state="$(current_state)"
	read_status
	print_status "$state"
}

cmd_wait() {
	local timeout="" start state
	while [ $# -gt 0 ]; do
		case "$1" in
		--timeout)
			[ $# -ge 2 ] || die "--timeout needs a value"
			timeout=$2
			shift 2
			;;
		--timeout=*)
			timeout=${1#--timeout=}
			shift
			;;
		*) die "unknown wait option: $1" ;;
		esac
	done
	case "$timeout" in '' | *[!0-9]*) [ -z "$timeout" ] || die "--timeout must be a whole number of seconds" ;; esac

	start="$(now)"
	while :; do
		state="$(current_state)"
		case "$state" in running | orphaned) ;; *) break ;; esac
		if [ -n "$timeout" ] && [ $(($(now) - start)) -ge "$timeout" ]; then
			echo "setup-async: timed out after ${timeout}s; still running"
			break
		fi
		sleep 2
	done
	read_status
	print_status "$state"
}

usage() {
	sed -n '2,/^set -uo pipefail/{/^set -uo/d;s/^# \{0,1\}//;p;}' "$SELF"
}

case "${1:-start}" in
start) cmd_start ;;
status) cmd_status ;;
wait)
	shift
	cmd_wait "$@"
	;;
__run) cmd_run ;;
-h | --help | help) usage ;;
*)
	usage >&2
	exit 64
	;;
esac
