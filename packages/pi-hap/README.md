# pi-hap

A human attention pad (hap) for [Pi](https://pi.dev): a memo in a pane beside the agent's terminal that lists only what needs the human (decisions, blocking questions, PRs ready for review). The agent log says what the agent did; the pad says what you must do.

The package has two parts that work together:

- `skills/hap`: the `/hap` skill. `open.sh` opens the pad pane, `check.sh` compares the pad with live GitHub state, and `SKILL.md` has the memo format and the rules for keeping it current.
- `extensions/hap-reminder.ts`: a Pi extension that stops the pad going stale. It adds a reminder to every run with the pad path and how long ago it was written, and continues a run once when something changed since the pad was last written or confirmed.

The skill still works alone in any harness that reads Agent Skills; only the reminder needs Pi.

## Requirements

- A Rex terminal (`REX_BLOCK` set), which provides the pad pane and draws the images mddog renders the pad as.
- [`mdd`](https://github.com/qu8n/mddog) (mddog), `gh` (authenticated), `jq`, and a POSIX `sh`.

## Install

```sh
pi install /path/to/pi-hap   # a local checkout of this directory; a git: or npm: source works once it is published
```

Then run `/skill:hap` in a session. The extension turns on once the session has run `open.sh`.

## How the extension decides to nudge

A run ends with one extra turn when the pad has not been rewritten or confirmed since the run started and any of these held:

- the human wrote to the agent;
- another agent sent an intercom message;
- a premind update arrived about a PR on the pad, or a merge, close, review or comment event arrived for any PR;
- `check.sh` finds a listed PR that is merged, closed, back to draft, or has changes requested, or a review or comment since the pad was last confirmed.

The agent answers by rewriting the pad or running `check.sh --ack`, which records "checked, still accurate" without redrawing the pad. `--ack` is refused while the pad lists a PR that no longer matches GitHub.

## Tests

```sh
sh tests/check.test.sh
```
