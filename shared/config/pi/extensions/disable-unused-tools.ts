import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// pi-background-tasks has no config switch for these; keep bg_run/bg_status/bg_logs/bg_kill/bg_result.
const DISABLED_TOOLS = new Set([
  "bg_delegate",
  "fusion_reason",
  "fusion_investigate",
  "fusion_research",
  "fusion_validate",
]);

export default function disableUnusedTools(pi: ExtensionAPI) {
  pi.on("session_start", () => {
    const active = pi.getActiveTools();
    const next = active.filter((name) => !DISABLED_TOOLS.has(name));
    if (next.length !== active.length) pi.setActiveTools(next);
  });
}
