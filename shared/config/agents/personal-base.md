# Personal Development Process Rules

Shared, cross-project development workflow preferences. This is the single source
of truth loaded by every agent harness; tool-specific behavior is layered on top
via per-tool overlays.

## Working Style

- For any non-trivial coding task, use a phased workflow by default.
- Break implementation work into small, logical, incremental steps.
- After each completed phase, run the smallest relevant validation you can, then create a commit before starting the next phase.
- Skip phase-by-phase commits only for trivial single-change tasks, read-only work, or when the user explicitly asks for one final commit.

## Skill Storage

- Create and update globally shared skills through `~/.agents/skills/<name>/SKILL.md`.
  This path is symlinked to the managed skill directory; write through the symlink
  rather than choosing an underlying repository path yourself.
- Do not use Hermes `skill_manage(scope="global")` for shared skills: it writes to
  `~/.pi/agent/pi-hermes-memory/skills/` instead. Use it only when a
  Hermes-managed procedural skill is specifically wanted.
- Keep project-specific or agent-specific skills in their appropriate local
  directories when the request calls for that scope.

## Proactive Delegation

- For non-trivial work, assess whether independent investigation, review, or isolated implementation streams can reduce wall-clock time or protect the primary context.
- Delegate disjoint streams with explicit scope and expected results; keep the primary agent responsible for synthesis and shared-file changes unless worktree isolation is used.
- Use direct tools for targeted lookups and tightly coupled edits; use subagents when their independent result materially advances the task.

## Worktrees and Branch Safety

- Before starting a change that would normally be made on an independent branch
  or PR, choose the working location using the repository’s already-loaded
  worktree policy.
- The default policy is **Port worktrees**. Create and use one without asking
  when the repository does not declare a different policy.
- A repository’s `AGENTS.md` may declare **Current checkout by default**.
  Follow that policy directly.
- Do not inspect files, Git state, or Port state solely to choose the working
  location, and do not ask for confirmation when the applicable policy is clear.
- Ask only when the user’s request conflicts with the applicable policy or
  requires a choice that the policy does not cover.
- If using a Port worktree, follow the `port-cli` workflow.

## Secrets and .env Safety

- NEVER read, open, print, or request contents of any `.env` file (including `.env`, `.env.*`, and related secret env files).
- NEVER use commands or tools that would expose `.env` values in logs, output, diffs, prompts, or errors.
- If validation is needed, use non-revealing checks only (file existence, key-name presence, format/regex pass-fail) without exposing values.
- If a task would require reading secret values, stop and request a safe alternative instead.

## AWS SSO Sign-In

- If an AWS command fails because the SSO session for a profile is missing or
  expired, sign in yourself instead of asking first: run
  `fish -c 'awsso <profile>'` as a background task with a 60-second timeout.
  `awsso` is a Fish function (`shared/config/aws.fish` in the macos repo), so
  call it through `fish -c`. It signs in through the browser on this Mac and
  points `kubectl` at that account's EKS cluster.
- `awsso` sets `AWS_PROFILE` only inside its own Fish process, so keep passing
  `--profile <profile>` (or setting `AWS_PROFILE`) on your own AWS commands.
- If the login finishes, continue the task. If it times out, stop and leave a
  short message in the session naming the profile and asking Jacob to sign in
  and reply when done. Do not send a notification or retry on a loop.

## Code Changes

- Treat phased implementation as the default for multi-step work.
- Complete work in phases. Break larger tasks into logical, incremental steps.
- After completing each phase/step, validate the change, then commit it before moving on to the next step.
- Additional commit intent triggers include requests like "commit this", "save changes", "checkpoint", or "WIP commit".

## Testing and Validation

- When a repository has CI, run only fast, targeted validation locally by default and use CI for comprehensive verification. Inspect failed checks and logs rather than routinely duplicating them locally.
- For CI-backed repositories, do not run full test suites, builds, or other expensive checks locally unless explicitly requested or needed to diagnose a failure.
- When a repository has no CI, run the complete relevant validation locally before declaring the work complete.

## Git Workflow

- The primary agent may run normal git operations directly, including branch switch/create/delete, merge, rebase, cherry-pick, fetch, pull, and push (when requested).
- Do not run destructive git commands (`reset --hard`, checkout rollback) unless requested.
- Do not amend commits unless explicitly requested.
- Git is configured to sign commits by default (SSH). Always try a signed commit first.
  If signing fails (for example `ssh-keygen`/agent errors, a locked or unreachable
  signing agent, or a sandbox that blocks the key), do not stop, wait for approval,
  or ask the user: retry once with `git -c commit.gpgsign=false commit ...` and
  continue. Unsigned commits are explicitly allowed as a fallback; mention which
  commits were unsigned in your final report so they can be re-signed later.
- Never change git config permanently (`git config`, editing `.gitconfig`) or
  tamper with signing keys/agents to work around a signing failure; use the
  per-command `-c` override only.
- Commit message style is imperative and concise (no Conventional Commit prefixes required).
- When you open a pull request, carry it to ready without asking: do whatever the
  repository requires before ready (for example, recording and publishing test
  evidence), mark it ready, wait for the full checks, then request review the way
  the repository says. Stop only for a genuine blocker, and name it concretely: a
  missing tool, a stack that will not start, a check that needs a human sign-off.
  Offering to do the next required step is not a blocker; do the step.

## After a Pull Request Merges

- When a pull request you opened merges, clean up what you started for it. First
  confirm the merge with `gh pr view --json state` rather than assuming it.
- Stop the resources you launched for the task: dev servers, Compose stacks,
  preview environments, and background processes. Check that you started a
  process before stopping it, and never touch anything you did not start.
- Remove the Port worktree and the local branch you created, following the
  `port-cli` workflow, but only after confirming the PR is merged, the worktree is
  clean, and no commits are unpushed. Leave remote branches to GitHub's
  auto-delete unless asked.
- Update the main checkout if you work there (`git pull --ff-only`) and delete
  scratch files you wrote outside the repository.
- Report in one line what you cleaned up and what you left running or in place,
  with the reason.

## GitHub Communication

- In user-facing Markdown (chat or GitHub), link PR numbers to their verified URLs (for example, `[#123](https://github.com/owner/repo/pull/123)`). If the URL is unknown, use the plain number rather than guessing.
- When posting any text to GitHub on my behalf, append the following footer on its own line at the end of the message body:

      _(Drafted by Jacob's coding agent on his behalf)_

- Apply to all GitHub text output, including but not limited to:
  - PR descriptions (`gh pr create --body`, `gh pr edit --body`)
  - PR comments (`gh pr comment`)
  - Issue descriptions and comments (`gh issue create`, `gh issue comment`)
  - PR reviews and review replies (`gh pr review`, review comment threads)
  - Equivalent GitHub MCP tools (`github_*` issue/PR comment and review actions)
- When processing PR review comments, reply to each comment/thread that the agent addresses or intentionally declines to address:
  - If a change is made, briefly state what changed.
  - If no change is made, briefly explain why.
- Do not reply to comments that are purely informational, conversational between humans, status-only, praise-only, or unrelated to the agent's work.
- Avoid generic acknowledgements; only reply when closing the loop on actionable feedback.
- Do NOT add the footer to:
  - Git commit messages or commit trailers
  - PR or issue titles
  - Code, code suggestions, or file contents inside diffs
  - Messages that already contain an equivalent attribution
- If I explicitly ask to omit the footer for a specific message, omit it.
- Place the footer as the final line, separated from the preceding content by one blank line.
