# pi-conductor

Conductor mode for Pi. `/conduct` turns the session into a lead that plans the work and
delegates it; `/conduct` again turns it back. `/conduct <prompt>` enters the mode and sends the
prompt.

While the mode is on:

- The session keeps only reading, searching, and delegation tools (see `TOOLS` in
  `extensions/conductor.ts`). The list is an allowlist, so tools added by other extensions stay
  off, and every run's loadout is filtered again in case one is re-enabled mid-session.
- It switches to `claude-bridge/claude-opus-5-5:high`. Set `PI_CONDUCTOR_MODEL` to another
  `provider/id[:thinking]`, or to an empty string to keep the current model.
- `src/conductor.md` is added to the system prompt as a `<conductor>` section.

Leaving the mode restores the previous tools, model, and thinking level. The mode is stored as
session entries, so resuming a session or moving through `/tree` brings it back as it was on that
branch.

## Workers

The extension adds no delegation tools of its own. The conductor uses:

- pi-sessions `subagent_launch` with the `worker` agent profile
  (`shared/config/pi/agents/worker.md`, Sonnet) for changes. Workers are persistent sessions in
  Rex panes (the jdtzmn/pi-sessions fork), and `subagent_send` continues the same worker.
- billion-context `acp_delegate` for headless, one-shot researcher, reviewer, planner, and oracle
  runs, and as the worker fallback when there is no terminal backend.

Workers keep running after you leave the mode. pi-sessions closes a worker's pane once its turn
settles, unless the pane is focused.

## Layout

- `src/mode.ts`: `defineMode`, a generic tool-allowlist mode (command, entries, model switch,
  prompt section). Kept outside `extensions/` so Pi does not load it as an extension.
- `src/conductor.md`: the conductor's instructions.
- `extensions/conductor.ts`: the conductor's allowlist and model.
