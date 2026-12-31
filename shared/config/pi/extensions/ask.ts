import { rm } from "node:fs/promises";
import { join } from "node:path";
import { SessionManager, type ExtensionAPI, type ExtensionContext } from "@earendil-works/pi-coding-agent";

// /ask <question> answers a side question in a copy of this session, in a Rex split, while this
// session keeps working. Each copy is an ordinary saved session, so /resume finds it later and
// /ask inside it branches again.

const ENTRY = "ask";

// Blocked when called rather than removed from the loadout, so the copy sends the same tool
// definitions as its parent and a provider's prompt cache has a chance to match.
const EDIT_TOOLS = new Set([
  "edit",
  "write",
  "replace",
  "replace_match",
  "insert",
  "copy",
  "move",
  "undo_last_change",
]);

const note = (parentId: string) =>
  `This session is a side conversation, copied from session ${parentId}. That session is still ` +
  "running and owns the work above: do not continue it, and ignore any step that was in progress. " +
  "Answer the user's side questions, starting with the next message. Look things up as needed, but " +
  "do not change files, git state, or anything outside this machine. If the user asks to send " +
  `something back, message session ${parentId}.`;

// Panes that Rex opens for a command, including the ones below, do not have rex on PATH.
const rexCommand = () => (process.env.REX_BIN_DIR ? join(process.env.REX_BIN_DIR, "rex") : "rex");

type Entry = ReturnType<ExtensionContext["sessionManager"]["getBranch"]>[number];

/** The newest entry that does not leave a tool call waiting for its result. */
function settledLeaf(branch: Entry[]): string | null {
  const answered = new Set<string>();
  for (let i = branch.length - 1; i >= 0; i--) {
    const entry = branch[i];
    if (entry.type !== "message") continue;
    if (entry.message.role === "toolResult") answered.add(entry.message.toolCallId);
    if (entry.message.role !== "assistant") continue;
    const waiting = entry.message.content.some((part) => part.type === "toolCall" && !answered.has(part.id));
    return waiting ? entry.parentId : branch[branch.length - 1].id;
  }
  return branch.at(-1)?.id ?? null;
}

/** Whether this session was opened by /ask. Copies of it made any other way are ordinary sessions. */
function isAsk(ctx: ExtensionContext): boolean {
  const id = ctx.sessionManager.getSessionId();
  return ctx.sessionManager
    .getEntries()
    .some((e) => e.type === "custom" && e.customType === ENTRY && (e.data as { id?: string })?.id === id);
}

export default function askExtension(pi: ExtensionAPI) {
  let ask = false;
  let lastPane: string | undefined;

  pi.on("session_start", (_event, ctx) => {
    ask = isAsk(ctx);
    ctx.ui.setStatus(ENTRY, ask ? "ask" : undefined);
  });

  pi.on("tool_call", (event) => {
    if (ask && EDIT_TOOLS.has(event.toolName)) {
      return { block: true, reason: "This is a side conversation opened with /ask, so it cannot edit files." };
    }
  });

  pi.registerCommand("ask", {
    description: "Ask a side question in a copy of this session, without interrupting it",
    handler: async (args, ctx) => {
      const fail = (message: string) => ctx.ui.notify(message, "error");
      const block = process.env.REX_BLOCK;
      if (ctx.mode !== "tui" || !block) return fail("/ask needs an interactive session in a Rex pane.");

      const file = ctx.sessionManager.getSessionFile();
      const leaf = settledLeaf(ctx.sessionManager.getBranch());
      if (!file || !leaf) return fail("Nothing to ask about yet: this session has no saved messages.");

      const question = args.trim();
      try {
        const copy = SessionManager.open(file);
        const copyFile = copy.createBranchedSession(leaf);
        if (!copyFile) return fail("Could not copy this session.");
        copy.appendCustomEntry(ENTRY, { id: copy.getSessionId() });
        copy.appendCustomMessageEntry(ENTRY, note(ctx.sessionManager.getSessionId()), false);
        copy.appendSessionInfo(`ask: ${question.slice(0, 60) || "side questions"}`);

        // The first question opens to the right; later ones, and questions asked from a side
        // conversation, stack below.
        const live = lastPane && (await pi.exec(rexCommand(), ["block", "inspect", lastPane])).code === 0;
        const split = await pi.exec(rexCommand(), [
          "split",
          "-b",
          live && lastPane ? lastPane : block,
          `--split=${live || ask ? "below" : "right"}`,
          "--label",
          question.slice(0, 40) || "ask",
          "-c",
          ctx.cwd,
          "--json",
          "--",
          "light",
          "--session",
          copyFile,
          // The leading space keeps Pi from reading "@name" as a file to attach.
          ...(question ? ["--", ` ${question}`] : []),
        ]);
        if (split.code !== 0) {
          await rm(copyFile, { force: true });
          return fail(split.stderr.trim() || "Rex could not open a pane.");
        }
        lastPane = (JSON.parse(split.stdout) as { block_ids: string[] }).block_ids[0];
      } catch (error: unknown) {
        fail(`/ask failed: ${error instanceof Error ? error.message : String(error)}`);
      }
    },
  });
}