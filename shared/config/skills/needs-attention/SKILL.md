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

The watch list lives in this conversation. End every message with `Watching: <targets> · orchestrator = <tab or none>`, then `Inbox on.`, so both survive summarization.

For Rex, `watch-rex.sh` (next to this file) polls every 30 seconds and exits when an agent pane **settles** (any state but `working`: `done`, `idle`, `blocked`, `error`) since its last snapshot, printing one row per settled pane: block, state, updated_at, session, tab label. Run it in the background so its exit wakes this session, and restart it after every wake:

```bash
bash <skill dir>/watch-rex.sh /tmp/needs-attention-$REX_BLOCK.tsv <target>...
```

In Pi, start it with `bg_run` (`isAgent: false`, no timeout), which wakes this session when it exits. A target is a session label (every tab in it) or `<session>:<tab label or window ID>`. The state file holds the latest state of every watched pane; delete it to sweep again from scratch (after summarization, or when the user asks for a fresh look). For herdr panes, poll `herdr agent list` the same way and read with `herdr agent read`.

## Triage

For each settled pane, read its tail with `rex capture -s <session> -b <block> --trim | tail -n 60` and decide what the user must do next. One pane is one **item**.

| Tier | When |
| --- | --- |
| 🔴 Blocked | The agent crashed (`error`), is stuck on a permission or tool failure, or a PR it calls ready has failing checks. |
| 🟠 Decision | The agent ends on a question, a proposal awaiting approval, or "should I go ahead?". |
| 🟡 Review | The agent reports a PR ready for review or ready to merge, or finished the task and waits for sign-off. |
| ⚪ Recorded | A design decision was made (approved, chosen, or relayed by the orchestrator). Goes to the decision log only; no alert. |

Stay silent when the tail shows the agent reporting progress mid-task, waiting on CI or another tab, or waiting on the orchestrator rather than the user. When the orchestrator already presents a tab's question to the user, fold it into the orchestrator's item and name the tab there. Use only what the tabs say; the inbox does not query GitHub or Linear for status.

An item is **resolved** when its pane goes back to `working` (check the state file on every wake) or the user says `done <n>`.

## Report

The user reads only the latest message, so every report is the whole inbox: every open item, highest tier first, oldest first within a tier. Post one whenever an item is added, changed, or resolved. Tag added or changed items `(new)`; resolved items simply drop out. Each item keeps its number until it resolves, so the user can refer to it.

```markdown
- 🟠 **2 · Router UI release orchestrator** (new): approve the card-hiding plan (points 1–6) for AGX-43?
  Holding off on re-orienting AGX-43 until you answer. Waiting 47m.
- 🟡 **4 · AGX-131 Typing dots gap**: [#21512](https://github.com/<owner>/<repo>/pull/21512) ready, checks green. Needs your review.
```

- One line for the item: number, tab (and pane, when the tab has several), what the user must do. One line of detail: the evidence and how long it has waited.
- Hyperlink every PR and Linear issue. Use a full URL that appears in the tail; for a bare `#123`, build the GitHub URL from `git -C <pane dir> remote get-url origin`, where the pane dir is the path in `rex block call -s <session> -b <block> pwd`. Leave a reference unlinked when neither source gives the URL.
- Panes have no URL. When the user says `go <n>`, switch the app to the pane's tab and focus the pane. `session.select` takes IDs, not labels (`rex block inspect -s <session> <block> --json` gives `.block.window_id`):

  ```bash
  rex -C <client> do session.select session_id=<session id> window_id=<window id> && rex focus -s <session> <block>
  ```

  The client is the app attached to this session (`rex client ls -s "$REX_BLOCK"`). When several are attached, ask once which one the user is on and remember it.

On `board`, post the same report followed by the decision log (date, decision, source tab, linked PR), then the watch-list footer.

## Relay

When the user answers an item (`2: logged in`, `2 yes, go ahead`, or a reply that plainly fits a single open item), carry it to the work. Ask which item only when the reply could fit more than one.

- **Route.** With an orchestrator watched and the item on another tab, send to the orchestrator: `From Jacob's inbox, for <tab label>: <reply>`. Add the item's question in a short clause when the reply alone would be unclear (`re "approve points 1–6?": yes`). Without an orchestrator, or when the item is the orchestrator's own, send the reply to the item's pane as written.
- **Send.** Rex: `rex send -s <session> -b <block> '<text>' && rex send-key -s <session> -b <block> enter`, as one line. First check the input box at the bottom of the pane's capture: if it holds the user's unsent draft, tell the user instead of typing into it. Herdr: `herdr agent prompt`.
- **Confirm.** After a few seconds, check that `program_status` is `working` or that the capture shows the text. Mark the item `relayed` in the next report; it resolves when the target picks it up and goes back to `working`. If the text sits unsent, say so and point to `go <n>`.

The relayed text carries the user's own words and decision. The inbox adds only routing (the prefix and the question clause), never instructions of its own.

## Guardrails

- A watched tab receives two things from the inbox: reads (`program_status`, `capture`, `pwd`, `focus` on `go`) and the user's relayed replies. Starting, interrupting, and closing tabs belong to the user and the orchestrator.
- Keep every message to the items. A wake that adds, changes, and resolves nothing produces no message: restart the watcher and stop.
