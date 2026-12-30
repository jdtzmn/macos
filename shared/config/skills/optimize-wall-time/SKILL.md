---
name: optimize-wall-time
description: Cut the elapsed time until work is merged. Use when opening or updating a pull request, acting on review findings or CI results, splitting work across subagents or worktrees, or about to wait on a slow check, build, agent, or person.
---

# Optimize wall time

The **critical path** is the chain of steps that decides the earliest moment the work can be merged: usually the last push, its CI run, review, and the user's decision. Time saved off that path saves nothing. Rework is the most expensive item on it, because one more push repeats CI and often review.

Find the critical path again whenever something finishes, fails, or unblocks.

## Pushing

A push restarts checks and can dismiss approvals, so spend each one deliberately.

- **First push: early.** Push the first coherent version that passes a quick local check (lint, or a test that takes seconds), and let CI run the full suite. Write the PR body while the code is being finished.
- **Later pushes: batched.** Collect every fix you already know about, run the quick check, and push once. While a review is still running, prepare its fixes locally and push when it has reported.
- **A finished fix goes out now.** Run slower local tests alongside CI, not before the push. An optional second opinion does not hold a push either.
- **A failure you can already see:** fix it without waiting for the rest of the run, unless other jobs are about to report failures that belong in the same push.
- **Ready means request review now.** Mark the PR ready and request review in the same step. CI and review run side by side.
- **Green and approved means hands off.** Tell the user it is ready to merge and stop pushing to it. Update it from the base branch only for a conflict, a failure the base branch caused, or a rule that requires it.
- **Merge order:** put the PR that unblocks others first, and say so when you report.

## Review findings

Check each finding against the code, then sort it by what it does, whatever label the reviewer gave it. A bug marked "nit" is still a bug.

- **Blocker** (wrong behavior, security, data loss, broken contract, a missing test for the requested behavior): fix it before merge, even on a green, approved PR.
- **Gap in what the user asked for:** fix it in this PR, or in one stacked on it.
- **Optional** (naming, style, nearby cleanup): include it when a push is happening anyway and it is quick and safe. Otherwise record it where the project tracks work, tell the user, and leave the PR alone.

Reply to each finding with what you did.

## Parallel work

Delegate a stream when it is independent and will take longer than writing its brief and checking its result.

- **Look before you delegate.** Read the errors and the code they point to first. Several failures often share one cause, and a fix you can already see is faster to make than to brief.
- Give each stream its own files, and its own worktree if it edits or runs git. State the goal, the limits, and what to return.
- Launch every ready stream in one turn, then work on something else yourself.
- Start each dependent task the moment its own inputs are done. Do not hold it for the rest of the batch.
- Run one job at a time that fills the CPU or memory (a full stack, a full build). Other sessions share this machine, so check load before starting one, and reuse a running service or existing build.

## Waiting

Before you wait, check that nothing useful is left: the PR body, the next task, a review of your own diff, cleanup.

- Run slow commands in the background with whatever the harness offers, and let its notification wake you. If it has none, make one blocking call with a timeout.
- An edit makes any running check that covers it stale. Stop that check and start a fresh one right after the edit, not when the old one ends.
- Save a slow command's output, so a second question does not need a second run.
- Stay quiet about routine progress. Speak up when something needs the user, fails, or finishes.

## The user's time

- Read what the question rests on, settle what you can from it, then ask at once. Put all open questions in one message, each with the conflict, a recommendation, and what happens if they agree. A second question costs a second wait.
- Build around the open decision while you wait. Write the code and tests with your recommendation as one named value, so the answer changes one line. Commit that part once they decide.
- For a choice that is cheap to reverse, take the recommended option and say so.
- Lead reports with the one thing they need to do.
