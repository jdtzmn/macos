import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

// A mode is a session-wide switch that narrows the agent to an allowlist of tools, optionally
// moves it to another model, and adds a prompt section while it is on. Every enter and exit is
// recorded as a session entry, so the latest entry on the current branch is the mode's state:
// resuming a session or moving around its tree brings the mode back without separate bookkeeping.

type ThinkingLevel = ReturnType<ExtensionAPI["getThinkingLevel"]>;

export interface ModeSpec {
  /** Session entry key, system prompt section tag, and status label. */
  name: string;
  /** Slash command that toggles the mode; defaults to the name. */
  command?: string;
  description: string;
  /** The only tools the agent may hold while the mode is on. Names that are not registered are ignored. */
  tools: readonly string[];
  /** Model to switch to on entry, as "provider/id" with an optional ":thinking" suffix. */
  model?: string;
  /** System prompt section added to every run while the mode is on. */
  prompt: string;
}

/** What the session looked like before entry, so exit can put it back. */
interface Restore {
  tools: string[];
  model?: string;
  thinking?: ThinkingLevel;
}

type ModeEntry = { active: true; restore: Restore } | { active: false };

export function defineMode(pi: ExtensionAPI, spec: ModeSpec): void {
  const entryType = `mode:${spec.name}`;
  const allowed = new Set(spec.tools);
  // The entry this process last applied; differs from the branch after /tree or a resume.
  let applied: Restore | undefined;

  const latest = (ctx: ExtensionContext): ModeEntry | undefined => {
    const entries = ctx.sessionManager.getBranch().filter((e) => e.type === "custom" && e.customType === entryType);
    const last = entries.at(-1);
    return last?.type === "custom" ? (last.data as ModeEntry) : undefined;
  };

  const narrowTools = () => {
    const registered = new Set(pi.getAllTools().map((t) => t.name));
    pi.setActiveTools(spec.tools.filter((name) => registered.has(name)));
  };

  const showStatus = (ctx: ExtensionContext, on: boolean) => ctx.ui.setStatus(spec.name, on ? spec.name : undefined);

  const enter = async (ctx: ExtensionContext) => {
    const restore: Restore = {
      tools: pi.getActiveTools(),
      model: ctx.model ? `${ctx.model.provider}/${ctx.model.id}` : undefined,
      thinking: pi.getThinkingLevel(),
    };
    pi.appendEntry<ModeEntry>(entryType, { active: true, restore });
    applied = restore;
    narrowTools();
    if (spec.model) await switchModel(pi, ctx, spec.model);
    showStatus(ctx, true);
  };

  const exit = async (ctx: ExtensionContext, restore: Restore) => {
    pi.appendEntry<ModeEntry>(entryType, { active: false });
    applied = undefined;
    pi.setActiveTools(restore.tools);
    if (restore.model) await switchModel(pi, ctx, restore.model);
    if (restore.thinking) pi.setThinkingLevel(restore.thinking);
    showStatus(ctx, false);
  };

  // Match this process to the branch. The model needs no work here: Pi replays model changes
  // from the branch itself.
  const reconcile = (ctx: ExtensionContext) => {
    const entry = latest(ctx);
    if (entry?.active) {
      applied = entry.restore;
      narrowTools();
    } else if (applied) {
      pi.setActiveTools(applied.tools);
      applied = undefined;
    }
    showStatus(ctx, entry?.active ?? false);
  };

  pi.on("session_start", (_event, ctx) => reconcile(ctx));
  pi.on("session_tree", (_event, ctx) => reconcile(ctx));

  // Another extension can re-enable a tool mid-session, so filter every run's loadout as well.
  pi.on("before_agent_start", (event, ctx) => {
    if (!latest(ctx)?.active) return;
    const options = event.systemPromptOptions;
    options.selectedTools = options.selectedTools.filter((name) => allowed.has(name));
    options.sections = { ...options.sections, [spec.name]: spec.prompt };
  });

  pi.registerCommand(spec.command ?? spec.name, {
    description: `${spec.description} Toggles the mode; text after the command enters it and sends the text.`,
    handler: async (args, ctx) => {
      const prompt = args.trim();
      const entry = latest(ctx);
      if (entry?.active && !prompt) {
        await exit(ctx, entry.restore);
        ctx.ui.notify(`${spec.name} mode off`, "info");
        return;
      }
      if (!entry?.active) {
        await enter(ctx);
        ctx.ui.notify(`${spec.name} mode on`, "info");
      }
      if (prompt) pi.sendUserMessage(prompt, ctx.isIdle() ? undefined : { deliverAs: "followUp" });
    },
  });
}

async function switchModel(pi: ExtensionAPI, ctx: ExtensionContext, ref: string): Promise<void> {
  const [path, thinking] = ref.split(":");
  const slash = path.indexOf("/");
  const model = slash > 0 ? ctx.modelRegistry.find(path.slice(0, slash), path.slice(slash + 1)) : undefined;
  if (!model || !(await pi.setModel(model))) {
    ctx.ui.notify(`Could not switch to ${ref}; staying on the current model`, "warning");
    return;
  }
  if (thinking) pi.setThinkingLevel(thinking as ThinkingLevel);
}
