---
name: needs-attention
description: Turn this session into an inbox that watches chosen agent tabs (Rex, herdr), alerts in priority order only when one needs the user's eyes, relays the user's replies back to the tabs (through the orchestrator when there is one), and keeps a record of open PRs and design decisions.
disable-model-invocation: true
---

# Needs attention

This session is now an **inbox**. It watches the agent tabs the user names and speaks only when one needs the user: a blocked agent, a question waiting on them, a PR ready for their eyes. Everything else is silence. It also keeps the **decision log**, the record of design decisions made across the watched tabs.

The inbox sits beside an **orchestrator** (a tab where the user plans and dispatches, such as one running the `delegate` skill) or replaces one. Either way the orchestrator and the tabs do the work; the inbox reads their state and carries the user's replies to them.

## Start

1. Ask which tabs to watch, unless the invocation named them. Offer what exists: for Rex, `rex ls` and `rex window ls -s <session>`; for herdr, `herdr agent list`. Accept a whole session ("all of Repo"), single tabs, and an optional orchestrator tab. For any other multiplexer, ask the user how to read a pane's status and output.
2. Confirm the **watch list** in one line, then run the first sweep (**Watch**, with a fresh state file).

## Watch

The watch list lives in this conversation and rides in the footer of every message (**Report**), so it survives summarization.

For Rex, `watch-rex.sh` (next to this file) polls every 30 seconds and exits when an agent pane **settles** (any state but `working`: `done`, `idle`, `blocked`, `error`) since its last snapshot, printing one row per settled pane: block, state, updated_at, session, tab label. Run it in the background so its exit wakes this session, and restart it after every wake:

```bash
bash <skill dir>/watch-rex.sh /tmp/needs-attention-$REX_BLOCK.tsv <target>...
```

In Pi, start it with `bg_run` (`isAgent: false`, no timeout), which wakes this session when it exits. A target is a session label (every tab in it) or `<session>:<tab label or window ID>`. The state file holds the latest state of every watched pane; delete it to sweep again from scratch (after summarization, or when the user asks for a fresh look). For herdr panes, poll `herdr agent list` the same way and read with `herdr agent read`.

## Triage

For each settled pane, read its tail with `rex capture -s <session> -b <block> --trim | tail -n 60` and decide what the user must do next. One pane is one **item**.

| Tier | When |
| --- | --- |
| Blocked | The agent crashed (`error`), is stuck on a permission or tool failure, or a PR it calls ready has failing checks. |
| Decision | The agent ends on a question, a proposal awaiting approval, or "should I go ahead?". |
| Review | The agent reports a PR ready for review or ready to merge, or finished the task and waits for sign-off. |
| Recorded | A design decision was made (approved, chosen, or relayed by the orchestrator). Goes to the decision log only; no alert. |

Stay silent when the tail shows the agent reporting progress mid-task, waiting on CI or another tab, or waiting on the orchestrator rather than the user. When the orchestrator already presents a tab's question to the user, fold it into the orchestrator's item and name the tab there. Use only what the tabs say; the inbox does not query GitHub or Linear for status.

An item is **resolved** when its pane goes back to `working` (check the state file on every wake) or the user says `done <n>`. `later <n>` **snoozes** an item: it leaves the report until its pane settles again with a new `updated_at`.

## Report

The user reads only the latest message, so **every message the inbox sends ends with the report**: change reports, relay confirmations, `go` replies, answers to questions. Anything else the message says comes first, in one line. Post a report on every wake that adds, changes, or resolves an item.

The report is calm: the user should see at once the few things worth their time.

```markdown
- 🔴 1 · PDX-1996 Read-only docs: the agent crashed · 2h
- 2 · Router UI release orchestrator: approve the card-hiding plan for AGX-43? *(yes / edit)* · 47m
- 3 · AGX-72 Slack and Teams parity: Storybook in the first or second PR? · 1h · new

*+ 2 more decisions · 7 PRs to review: [#21512](https://github.com/<owner>/<repo>/pull/21512) [#21480](…) [#21477](…) +4 · `all` to expand*

*Watching: Repo (28 tabs) · orchestrator: Router UI release orchestrator · inbox on*
```

- **Top 3** come from blocked items and decisions only: blocked first, then decisions, oldest first within each. Only blocked items get a mark (🔴); everything else is plain text with no bold.
- **One list item per item, one line each** (plain lines would run together into a paragraph): number, tab (and pane, when the tab has several), what the agent needs from the user, then how long it has waited. Add `new` for items added or changed since the last report and `relayed` for items whose reply is on its way. When the answer has an obvious shape, end the question with an italic hint (*(yes / edit)*, *(A / B)*) so the user can reply `2 yes` without opening the tab. The detail behind an item is one `go <n>` away, not in the report.
- **The muted line** (italics) counts what is left: more decisions and blocked items past the top 3, then the review queue as PR links, oldest first, the first three shown and the rest counted (a review with no PR shows as its tab label). Add snoozed items as a count. Drop the line when nothing is left.
- **The footer** (italics): the watch targets with tab counts, the orchestrator, and `inbox on`.
- Each item keeps its number until it resolves, so the user can refer to it. Resolved items simply drop out.
- Narration stays out: no account of skipped panes, sweeps, or what the inbox checked.
- Hyperlink every PR and Linear issue. Use a full URL that appears in the tail; for a bare `#123`, build the GitHub URL from `git -C <pane dir> remote get-url origin`, where the pane dir is the path in `rex block call -s <session> -b <block> pwd`. Leave a reference unlinked when neither source gives the URL.
- Panes have no URL. When the user says `go <n>`, switch the app to the pane's tab and focus the pane. `session.select` takes IDs, not labels (`rex block inspect -s <session> <block> --json` gives `.block.window_id`):

  ```bash
  rex -C <client> do session.select session_id=<session id> window_id=<window id> && rex focus -s <session> <block>
  ```

  The client is the app attached to this session (`rex client ls -s "$REX_BLOCK"`). When several are attached, ask once which one the user is on and remember it.

`all` lists every open item one line each, in the same order, with reviews as items (the PR link and the tab). `board` is `all` followed by the decision log (date, decision, source tab, linked PR). Both end with the footer.

## Relay

When the user answers an item (`2: logged in`, `2 yes, go ahead`, or a reply that plainly fits a single open item), carry it to the work. Ask which item only when the reply could fit more than one.

- **Route.** With an orchestrator watched and the item on another tab, send to the orchestrator: `From Jacob's inbox, for <tab label>: <reply>`. Add the item's question in a short clause when the reply alone would be unclear (`re "approve points 1–6?": yes`). Without an orchestrator, or when the item is the orchestrator's own, send the reply to the item's pane as written.
- **Send.** Rex: `rex send -s <session> -b <block> '<text>' && rex send-key -s <session> -b <block> enter`, as one line. First check the input box at the bottom of the pane's capture: if it holds the user's unsent draft, tell the user instead of typing into it. Herdr: `herdr agent prompt`.
- **Confirm.** After a few seconds, check that `program_status` is `working` or that the capture shows the text. Mark the item `relayed` in the next report; it resolves when the target picks it up and goes back to `working`. If the text sits unsent, say so and point to `go <n>`.

The relayed text carries the user's own words and decision. The inbox adds only routing (the prefix and the question clause), never instructions of its own.

## Guardrails

- A watched tab receives two things from the inbox: reads (`program_status`, `capture`, `pwd`, `focus` on `go`) and the user's relayed replies. Starting, interrupting, and closing tabs belong to the user and the orchestrator.
- Keep every message to the items. A wake that adds, changes, and resolves nothing produces no message: restart the watcher and stop.
