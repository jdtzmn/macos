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

1. Run `sh <skill dir>/open.sh`, where `<skill dir>` is the directory containing this SKILL.md. It prints the pad path; remember it, since every update rewrites that file. Running it again is safe: it reuses this pane's pad file and pad pane, and reopens the pane if the human closed it.
2. Read the pad. If it already has entries, keep the ones that still apply.
3. Rewrite the pad with what needs the human now (format below).
4. Done when `rex capture -b "$(cat <pad path>.pane)" --trim` shows a status row with the pad's file name or `Reloaded`. The memo itself is drawn as an image, so its text never appears in the capture. Tell the human the pad path.

## Keep it current

The pad always shows what needs the human right now. From `/hap` until the session ends, rewrite the whole file (never append) before you end any turn in which one of these happened:

- A PR on the pad merged, closed, went back to draft, or got a review or comment.
- The human wrote anything in chat: an answer, a decision, a priority, a change of plan. Remove or reword the entries it settles.
- A new PR opened, or a PR became ready for review (checks pass, marked ready): add it.
- You hit a new decision or blocking question.
- Work moved on: refresh the closing summary.

Updating the pad is bookkeeping, not new work. Do it even when a reminder says to use only its update, to continue assigned work, or not to invent new work, and even when your reply needs no other tool call. A short reply with no tool calls is the usual way the pad goes stale.

Last step of every reply: compare the time in the pad's status line (or `sh <skill dir>/check.sh`) with what has happened since. If anything on the list above happened after that time, rewrite the pad. If nothing did, run `sh <skill dir>/check.sh --ack` to record that you checked.

`<skill dir>/check.sh` compares the pad's PR links with GitHub and prints `STALE` (merged, closed, draft, or changes requested but still listed) or `CHECK` (a review or comment since the pad was last confirmed). It refuses `--ack` while anything is `STALE`: rewrite the pad instead.

If the conversation is compressed or handed off, copy this section's trigger list, the pad path, the absolute paths of `open.sh` and `check.sh`, and the time of the last write word for word into the summary under a single `hap:` line. A summary that says only "keep the hap pad current" loses the rules.

In Pi, the extension in the `pi-hap` package that ships this skill adds a `<hap-reminder>` with the pad path and its age to every run and continues a run once when the pad is stale at the end. Treat those as the rules above, not extra instructions.

## Memo format

A status line first, then one entry per item, highest priority first. A closing summary of the work comes last. No section headings.

An entry is a title line and one or two sentences. A PR that can merge only after another PR is a **child**: it sits under that **leader** as a quote rather than in its own slot, so the merge order is visible at a glance. A leader that is not itself an item (someone else's PR, or one not ready yet) gets an unnumbered title so its children have something to sit under.

```md
**Waiting on you** · 14:02

### 1. Should the limit be 100 or 1,000 requests per minute?
Recommend 1,000: the largest customer averages 600 per minute today. The rollout agent is waiting on this.

### 2. [Add per-customer rate limiter (#42)](https://github.com/example/billing/pull/42)
Rejects requests above the limit with HTTP 429 for [BIL-7](https://linear.app/example/issue/BIL-7). Checks pass.

> **↳ 3. [Show each customer's limit in the dashboard (#43)](https://github.com/example/billing/pull/43)**
>
> Adds a usage bar per customer. Checks pass.

### [Ana's shared metrics client, not yours (#38)](https://github.com/example/billing/pull/38)

> **↳ 4. [Count 429 responses in metrics (#44)](https://github.com/example/billing/pull/44)**
>
> Tags each rejected request with its customer. Checks pass.

---
Adding rate limits to the billing API in `~/code/billing`. The limiter is built and tested.
```

Rules:

- The status line is one of:
  - `**Waiting on you**`: you have stopped and cannot continue until the human answers.
  - `**Working**`: you are still making progress; entries can wait.
  - `**Finished**`: the task is done; only review items remain.

  Follow it with the time of the update.
- Order top-level entries by priority. An entry ranks as high as anything it unblocks, and an entry an agent is waiting on comes before a PR that is merely ready. A priority the human names wins.
- Every PR in a stack is a child of the stack's base, listed in merge order. Write a child as a quote: `↳` before its number, and a blank `>` line between title and sentence, because Markdown otherwise joins them into one line.
- Number entries down the screen (1, 2, 3, children included) and renumber on every rewrite, so "do 2" in chat means the second entry as currently shown.
- Decision and blocking-question titles are the question itself.
- A PR title describes the change and ends with `(#ID)`; the whole title after the number is a link to the PR. Link whole titles only, so the title reads as one link.
- Link every PR number and Linear issue ID in the descriptions and summary too. Use URLs you have confirmed, such as from `gh pr view <n> --json url` or a Linear lookup; leave the ID as plain text when you cannot.
- Write "Nothing needs you right now." under the status line when there are no items.
- Make each entry stand alone: name things in full, so "the fix" becomes "the login redirect fix in `src/auth.ts`".
- Keep it to one screen.
