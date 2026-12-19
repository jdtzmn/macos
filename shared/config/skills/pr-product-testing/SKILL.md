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
- **A recorder** for the surface under test (step 3): `agent-browser doctor` for web, `vhs --version`
  for a CLI or TUI.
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
evidence. Keep videos under 100 MB and screenshots under 10 MB. Name files by scenario ID.

- **Web UI:** any screen or browser recording works (`.webm`, `.mp4`, `.mov`, `.gif`). With nothing
  else at hand, use `agent-browser`:

  ```bash
  agent-browser record start "$EVIDENCE/S1.webm" http://localhost:3000/<route>
  # ...perform the scenario's steps...
  agent-browser record stop
  ```

  agent-browser's WebM stores full-range colour, which browsers play washed out. Re-encode before
  attaching:

  ```bash
  ffmpeg -i S1.webm -vf scale=in_range=full:out_range=limited,format=yuv420p \
    -color_range tv -c:v libx264 -crf 23 -movflags +faststart S1.mp4
  ```

- **CLI or TUI:** use the `record-cli-demo-with-vhs` skill: one tape per scenario against the real
  binary in an isolated fixture, attaching the MP4 (or GIF). Keep the `.tape` beside the recording
  so the scenario can be re-run.
- **Slack, email, or an agent turn:** a screen recording of the conversation plus a short text
  transcript; for an agent turn, include the trace ID.
- **An API:** a request-and-response transcript.

A screenshot alone counts only when the change is wording alone; otherwise screenshots go beside a
recording, not in place of one. With no way to record video, stop and say so.

This is evidence, not marketing: plain and complete beats polished. Reach for `openscreen-demo` only
when the user asks for a polished demo video.

## 4. Publish and fill in the table

Write the PR body's `## Product testing` section, replacing any previous one and leaving the rest of
the body intact:

```markdown
## Product testing

Tested at `<short-sha>`.

| ID | Scenario | Steps | Expected | Observed |
|----|----------|-------|----------|----------|
| S1 | Invitee sees the pending invitation | … | … | … |

### S1: Invitee sees the pending invitation

![S1](./S1.mp4)
```

- **Steps:** what was done, short enough to repeat by hand.
- **Expected:** the result from your scenario list.
- **Observed:** what the recording shows, described from the recording. When it differs from
  Expected, the feature is not done: fix it, record again, and publish again.

Save the full body as `body.md` in the evidence directory and upload in one command; `gh` rewrites
each `./S1.mp4` reference to the uploaded asset:

```bash
cd "$EVIDENCE"
gh pr edit <pr> --body-file body.md --attach ./S1.mp4 --attach ./S2.mp4
```

Done when every scenario has a recording attached, every Observed cell matches what its recording
shows, and the tested commit is on the PR branch. Then continue carrying the PR to ready.
