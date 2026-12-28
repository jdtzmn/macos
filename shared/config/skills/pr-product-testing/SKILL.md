---
name: pr-product-testing
description: Product-test a user-visible change by hand-driving each scenario, recording it, and attaching the recordings with a Steps/Expected/Observed table to the PR body. Use, unasked, before marking ready any PR whose diff changes what a user sees or does (web UI, CLI/TUI, API, messages); also when asked to product-test, record, or prove a feature works before merge.
---

# Product testing

A PR that changes what a user sees or experiences shows the feature working before it is ready for
review. The proof is one **recording** per scenario, attached to the PR body, plus a table whose
**Observed** column says what each recording shows.

## When this runs

- **Automatically, as part of carrying a PR to ready.** When you open or ready a PR whose diff
  changes user-visible behaviour, product-test it before marking it ready. The user does not ask
  for this each time; it is a standing expectation, like passing CI.
- **Once per PR, then again only for stale scenarios.** Changing user-visible code after recording
  makes the affected recordings stale: re-record those, keep the rest.
- **Not for invisible changes.** Refactors, tests, CI, internal tooling, and docs-only diffs get no
  recordings; write one line in the PR body's `## Product testing` section saying why.
- **On request, even without a PR.** Then keep the artifacts local and report their paths.

**The repository's own process wins.** If the repository has a product-testing skill (for example
`.agents/skills/product-testing/SKILL.md`), an evidence script, a PR template section, or a CI check
for it, follow that, and use this skill only for what it leaves open.

## 0. Check the prerequisites

Confirm the run can finish before writing anything, so a blocker surfaces in the first minute:

- **GitHub CLI with `gh pr edit --attach`** (2.99 or newer), signed in, and the PR reachable:
  `gh --version`, `gh auth status`, `gh pr view`. When `gh` is too old, the human must upgrade it;
  recordings go only to the PR, never to another host.
- **A recorder** for the surface under test (step 3): `agent-browser doctor` for web, OpenScreen's
  MCP tools for a native desktop app, `vhs --version` for a CLI or TUI. `agent-browser --version`
  must be 0.37 or newer: older versions reload the page when recording starts, so every video opens
  on the loading state.
- **The evidence script** runs: `<this skill's directory>/scripts/pr-evidence --help`. It needs
  `python3` (3.9+); with `uv` installed it also brings its own ffmpeg.
- **A way to run the feature**: the dev server, local stack, Storybook, or a dev tenant, started
  now.

A missing prerequisite is the only reason to stop: tell the human which one and the command that
failed. Otherwise carry on through publishing without asking; an offer to record later leaves the
PR stuck as a draft.

## 1. Write the scenario list before running anything

Read the diff and list what a user can now do or see. Give each scenario an ID (`S1`, `S2`, …), a
one-line title, and the expected result. Cover every branch the diff adds, not only the success
path:

- the error, empty, and loading states the change renders
- a user without the permission the feature checks
- a second visit, reload, or re-run, when the change keeps state
- the copy in every place it appears, when the change adds strings
- for a CLI: bad input, `--help`, and non-zero exit paths the change touches

Done when every new branch in the diff maps to a scenario, or you can name why it has none.

## 2. Run the feature for real

Pick where each scenario runs by what its result depends on. The test: could a real service make
the Expected result wrong while the screen still shows it from mocked data? Then that scenario
needs real services (local stack or dev tenant); otherwise an isolated component harness such as
Storybook is enough.

- Use synthetic data in a local or dev environment, never production. Recordings are visible to
  everyone who can see the PR, which for a public repository is everyone.
- Test flag-gated features with the flag **on**, since flipping it later skips this check.
- Record from committed code and push it, so each recording maps to a commit on the PR branch.

## 3. Record each scenario

One recording per scenario, from its first step to the result, so each table row maps to its own
evidence. Keep videos under 100 MB and screenshots under 10 MB.

- **Web UI:** record with `agent-browser`. It runs headless, needs no screen-recording permission,
  keeps the page at full frame so text stays legible, and the publish script fixes its colours:

  ```bash
  agent-browser open http://localhost:3000/<route>
  agent-browser wait --text "<text only the loaded scenario shows>"
  agent-browser snapshot -i   # prints the refs, such as @e1
  agent-browser batch --bail "record start $EVIDENCE/S1.webm" "wait 1000" "click @e1" "wait 1000"
  # ...any steps that depend on what the page now shows...
  agent-browser record stop
  ```

  The video must open on the loaded page, so load it before recording:
  - Wait for text from the scenario's own content. Navigation and sidebar text appears while the
    content is still loading.
  - Put the first step in the same `batch` as `record start`, and batch later steps that need no
    decision from you. Time you spend between commands is filmed as a still page.
  - Pass a URL to `record start` only when loading is what the scenario tests; it films the load.
  - A recording does not follow a new tab. Switch to the tab, then start another recording.

  Use OpenScreen (the `openscreen-demo` skill) instead only when the user asks for a polished video.
  It records a visible window on the user's screen, so it is slower to drive and its auto-zoom does
  not reliably land on the result.
- **Native desktop app:** record with OpenScreen's MCP tools if they are available, following the
  `openscreen-demo` skill's recording, "Cut dead time" and export steps only; this skill replaces its
  storyboard length targets and its PR or X delivery step. Hold the result on screen for about two seconds before
  stopping so it is readable. Otherwise use any screen recorder (`.mp4`, `.mov`, `.webm`, `.gif`).

- **CLI or TUI:** use the `record-cli-demo-with-vhs` skill: one tape per scenario against the real
  binary in an isolated fixture, hiding a slow start as that skill shows. Attach the MP4, plus the
  visible output as a `.txt` transcript when the exact text matters.
- **Slack, email, or an agent turn:** a screen recording of the conversation plus a short text
  transcript (under 20 KB); for an agent turn, include the trace ID.
- **An API:** a request-and-response transcript.

A screenshot alone counts only when the change is wording alone; otherwise screenshots go beside a
recording, not in place of one. With no way to record video, stop and say so.

## 4. Publish and fill in the table

`P=<this skill's directory>/scripts/pr-evidence`, run from the PR's worktree:

```bash
$P add S1 "$EVIDENCE/S1.webm" --title "Invitee sees the pending invitation"
$P add S2 "$EVIDENCE/S2.mp4" "$EVIDENCE/S2.txt" --title "Bad input exits 2 with a hint"
git push            # the tested commit must be on the PR branch
$P publish          # --dry-run prints the new body without touching the PR
```

`add` refuses uncommitted or untracked changes, because it records HEAD as the commit each scenario
was recorded against. It re-encodes a full-range video (agent-browser's WebM plays washed out
otherwise) to an MP4. `publish` writes the PR body's `## Product testing` section (the scenario
table, one subsection per scenario with its recordings attached, and a hidden comment with each
scenario's commit), replacing any previous section and leaving the rest of the body alone. Then edit
the PR body and replace every `TODO`:

- **Steps:** what was done, short enough to repeat by hand.
- **Expected:** the result from your scenario list.
- **Observed:** what the recording shows, described from the recording. When it differs from
  Expected, the feature is not done: fix it, record again, and publish again.

After user-visible code changes, re-record only the affected scenarios, `add` them again (that
replaces their recordings), and publish again. Steps and Expected carry over; Observed resets for
each re-recorded scenario.

Done when every scenario has a recording attached, no `TODO` remains, every Observed cell matches
what its recording shows, and the tested commit is on the PR branch. Then continue carrying the PR to
ready.
