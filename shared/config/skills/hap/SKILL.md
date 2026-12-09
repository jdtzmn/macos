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

1. Run `sh ~/.agents/skills/hap/open.sh`. It prints the pad path; remember it, since every update rewrites that file. Running it again is safe: it reuses this pane's pad file and pad pane, and reopens the pane if the human closed it.
2. Read the pad. If it already has entries, keep them and their numbers.
3. Rewrite the pad with what needs the human now (format below).
4. Done when `rex capture -b "$(cat <pad path>.pane)" --trim` shows the memo text. Tell the human the pad path.

## Keep it current

The pad always shows what needs the human right now. From `/hap` until the session ends, rewrite the whole file (never append) before you end each turn in which any of these happened:

- The human answered, decided, or reviewed something: remove that entry.
- The plan changed: drop entries that no longer apply, add new ones.
- You hit a new decision or blocking question, or a PR became ready for review: add it.
- Work moved on: refresh the closing summary.

Check the pad against the current state of the work before each reply, even when nothing seems to have changed.

## Memo format

A status line first, then one entry per item: a title line and one or two sentences. No section headings. A closing summary of the work comes last.

```md
**Waiting on you** · 14:02

### 1. Should the limit be 100 or 1,000 requests per minute?
Recommend 1,000: the largest customer averages 600 per minute today. Waiting delays only the rollout.

### 2. [Add per-customer rate limiter (#42)](https://github.com/example/billing/pull/42)
Rejects requests above the limit with HTTP 429. Checks pass.

---
Adding rate limits to the billing API in `~/code/billing`. The limiter is built and tested.
```

Rules:

- The status line is one of:
  - `**Waiting on you**`: you have stopped and cannot continue until the human answers.
  - `**Working**`: you are still making progress; entries can wait.
  - `**Finished**`: the task is done; only review items remain.

  Follow it with the time of the update.
- Number every title (`### 1. ...`) so the human can say "do 2" in chat. A number stays with its entry and is never reused, so gaps are fine and new entries take the next number.
- Decision and blocking-question titles are the question itself.
- A PR title describes the change and ends with `(#ID)`; the title after the number is a link to the PR.
- Write "Nothing needs you right now." under the status line when there are no items.
- Make each entry stand alone: name things in full, so "the fix" becomes "the login redirect fix in `src/auth.ts`".
- Keep it to one screen.
