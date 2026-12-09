---
name: hap
description: Human attention pad. Mirror what needs the human into a live memo in a pane beside this terminal.
disable-model-invocation: true
---

# Human attention pad (hap)

The pad is a memo in a pane to the right of this terminal. The agent log says what you did; the pad lists only what the human must act on. Write it for someone returning after hours away with zero context.

## What belongs on the pad

Exactly three kinds of item:

- **Decision:** a choice only the human can make, with your recommendation.
- **Blocking question:** something you cannot proceed without.
- **PR ready for review:** an open pull request that is fully ready (checks pass, marked ready, nothing left for you to do).

Everything else stays in the log.

## Start

1. Pick the pad file: `pad="${TMPDIR:-/tmp}/hap-$(date +%s).md"`. Remember the path; every update rewrites this file.
2. Write the first memo to `$pad` (format below).
3. Open the pad to the right, keeping focus here:

   ```sh
   rex split -b "$REX_BLOCK" --split=right --ratio 40 --focus=false --label HAP --json -- \
     sh -c 'while :; do clear; fold -s -w "$(tput cols)" "$0" | bat -pl md --paging=never --color=always; sleep 2; done' "$pad"
   ```

4. Done when `rex capture -b <new block id> --trim` shows the memo text. Tell the human the pad path.

## Keep it current

Rewrite the whole file (never append) when an item appears, changes, or is resolved. Remove resolved items.

## Memo format

```md
# Human attention pad: <task, in plain words>
An AI agent is working on this task and keeps this list of what needs you. Updated <time>.

## Summary
Two sentences: what the agent is doing, and where it stands.

## Decisions
1. **<The choice, as a question>** Options and the agent's recommendation. Why it matters. What waiting costs.

## Blocking questions
1. **<The question>** What is stuck until it is answered, and where.

## PRs ready for review
1. **<PR title>** <URL>. What it changes and why, in one line.
```

Rules:

- Write "None" under an empty heading.
- Make each item stand alone: name things in full, so "the fix" becomes "the login redirect fix in `src/auth.ts`".
- Put the exact place to act (path, URL, or command) in every item.
- Keep it to one screen.
