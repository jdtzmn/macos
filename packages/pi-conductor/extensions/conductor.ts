import { readFileSync } from "node:fs";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";
import { defineMode } from "../src/mode.ts";

// Conductor mode: /conduct turns this session into a lead that plans and delegates. Changes go to
// persistent pi-sessions workers (Rex panes, agent profile "worker"); read-only questions go to
// headless billion-context delegates. The lead keeps only reading and delegation tools.

const TOOLS = [
  // Read and search
  "read",
  "grep",
  "find",
  "ls",
  "outline",
  // Persistent workers (pi-sessions)
  "subagent_launch",
  "subagent_send",
  "subagent_list",
  "subagent_cancel",
  // Headless delegates (billion-context)
  "acp_delegate",
  "acp_delegate_wait",
  "acp_delegate_cancel",
  // Context and memory
  "ask_user_question",
  "memory_search",
  "session_search",
  "session_recall",
  "compress",
  "decompress",
  "search_context",
  "acp_status",
];

export default function (pi: ExtensionAPI) {
  defineMode(pi, {
    name: "conductor",
    command: "conduct",
    description: "Plan and delegate: the session directs workers instead of editing.",
    tools: TOOLS,
    // The lead's judgment shapes every worker's task, so it gets the strongest model; the
    // worker profile puts the volume work on a cheaper one. "" keeps the current model.
    model: process.env.PI_CONDUCTOR_MODEL ?? "claude-bridge/claude-opus-5-5:high",
    prompt: readFileSync(new URL("../src/conductor.md", import.meta.url), "utf8").trim(),
  });
}
