import { existsSync, readFileSync, realpathSync, statSync } from "node:fs";
import { dirname, join, normalize } from "node:path";
import { fileURLToPath } from "node:url";
import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// Keeps the hap pad (see ../skills/hap/SKILL.md) current without relying on the agent
// remembering the skill after context compression.
//
//  1. Every run start gets a fresh reminder with the pad path and how long ago it was written.
//     It is regenerated each turn, so compressing the conversation cannot lose it.
//  2. When a run ends and something changed since the pad was last written or confirmed (the
//     human wrote, a premind or intercom message arrived, a PR on the pad merged or got
//     reviewed), the run continues once with a nudge to rewrite or confirm the pad.
//
// Active only after the session has run the skill's open.sh. "Confirmed" means
// `check.sh --ack` touched <pad>.ack; "written" is the pad's own mtime.

// The skill ships beside this extension in the pi-hap package. Resolve symlinks first, since
// the skill is also exposed to other harnesses through a symlink.
const SKILL_DIR = join(dirname(realpathSync(fileURLToPath(import.meta.url))), "..", "skills", "hap");
const CHECK_SH = join(SKILL_DIR, "check.sh");
const OPEN_COMMAND = /\bsh\s+\S*hap\/open\.sh\b/;
const PAD_PATH = /hap-[^/\s]+\.md$/;
const DRIFT_TTL_MS = 45_000;
// Premind event kinds that can change what belongs on the pad even for a PR that is not on it.
const STATE_EVENT = /\b(pr\.(merged|closed)|review\.[a-z_]+|(issue|review)_comment\.(created|edited)|reviewer\.requested)\b/;

const clock = (ms: number) =>
	new Date(ms).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit", hour12: false });

function ago(ms: number): string {
	const mins = Math.max(0, Math.round((Date.now() - ms) / 60_000));
	if (mins < 1) return "just now";
	if (mins < 60) return `${mins}m ago`;
	return `${Math.floor(mins / 60)}h ${mins % 60}m ago`;
}

function mtime(path: string): number {
	try {
		return statSync(path).mtimeMs;
	} catch {
		return 0;
	}
}

function textOf(content: unknown): string {
	if (typeof content === "string") return content;
	if (!Array.isArray(content)) return "";
	return content.map((part: any) => (part?.type === "text" ? String(part.text ?? "") : "")).join("\n");
}

export default function hapReminder(pi: ExtensionAPI) {
	let pad: string | undefined;
	let runStart = 0;
	let nudged = false;
	let required: string[] = [];
	let drift: { touched: number; at: number; lines: string[] } | undefined;

	const touchedAt = (path: string) => Math.max(mtime(path), mtime(`${path}.ack`));
	const paneRelativePad = () => {
		const block = process.env.REX_BLOCK;
		return block ? join(process.env.TMPDIR || "/tmp", `hap-${block.replace(/^block:/, "")}.md`) : undefined;
	};

	// The pad's own text says which PRs it lists and whether a given PR is among them.
	const padMentions = (path: string, pr: string) => {
		try {
			const text = readFileSync(path, "utf8");
			return text.includes(`/pull/${pr})`) || new RegExp(`#${pr}\\b`).test(text);
		} catch {
			return false;
		}
	};

	const padHasPullRequests = (path: string) => {
		try {
			return /\/pull\/\d+/.test(readFileSync(path, "utf8"));
		} catch {
			return false;
		}
	};

	async function liveDrift(path: string): Promise<string[]> {
		const touched = touchedAt(path);
		if (drift && drift.touched === touched && Date.now() - drift.at < DRIFT_TTL_MS) return drift.lines;
		if (!existsSync(CHECK_SH) || !padHasPullRequests(path)) return [];
		try {
			const result = await pi.exec("sh", [CHECK_SH, path], { timeout: 20_000 });
			const lines = result.stdout.split("\n").filter((line) => /^(STALE|CHECK) /.test(line));
			drift = { touched, at: Date.now(), lines };
			return lines;
		} catch {
			return [];
		}
	}

	pi.on("session_start", (_event, ctx) => {
		pad = undefined;
		drift = undefined;
		const expected = paneRelativePad();
		let saved: string | undefined;
		for (const entry of ctx.sessionManager.getEntries() as any[]) {
			if (entry.type === "custom" && entry.customType === "hap-pad" && typeof entry.data?.path === "string") {
				saved = entry.data.path;
			}
		}
		// A resumed session in a different pane has no pad until it runs open.sh again.
		if (saved && expected && normalize(saved) === normalize(expected) && existsSync(saved)) pad = saved;
	});

	pi.on("tool_result", (event: any) => {
		if (event.toolName !== "bash" || event.isError) return;
		const command = event.input?.command;
		if (typeof command !== "string" || !OPEN_COMMAND.test(command)) return;
		const path = textOf(event.content).trim().split("\n").pop()?.trim();
		if (!path || !PAD_PATH.test(path) || !existsSync(path)) return;
		pad = path;
		pi.appendEntry("hap-pad", { path });
	});

	pi.on("before_agent_start", async (event: any) => {
		if (!pad || !existsSync(pad)) return;
		const path = pad;
		runStart = Date.now();
		nudged = false;
		required = [];

		const notes: string[] = [];
		if (event.messageType === "user") {
			required.push("the human wrote to you");
		} else if (event.message?.customType === "premind-reminder") {
			const body = textOf(event.message.content);
			const pr = /PR update for \S*#(\d+)/.exec(body)?.[1];
			const onPad = pr !== undefined && padMentions(path, pr);
			if (onPad || STATE_EVENT.test(body)) {
				required.push(`premind reported a change to ${pr ? `#${pr}` : "a PR"}${onPad ? ", which is on the pad" : ""}`);
			}
			if (onPad) notes.push(`This premind update is about #${pr}, which is on your pad.`);
			else if (pr) notes.push(`If #${pr} is now ready for review and not on the pad, add it.`);
		} else if (event.message?.customType === "intercom_message") {
			required.push("another agent messaged you");
		}

		const written = mtime(path);
		const confirmed = touchedAt(path);
		const lines = await liveDrift(path);
		const content = [
			"<hap-reminder>",
			`hap pad: ${path} · rewritten ${clock(written)} (${ago(written)}) · last confirmed current ${clock(confirmed)} (${ago(confirmed)})`,
			...notes,
			...(lines.length ? ["The pad no longer matches GitHub:", ...lines.map((line) => `- ${line}`)] : []),
			'Updating the pad is bookkeeping, never "new work": do it even when another reminder says to use only its update or not to invent work.',
			"Before ending this turn, rewrite the whole pad if a PR on it merged, closed, went back to draft, or got a review; if the human answered or decided anything; if a PR became ready for review; or if a new PR opened.",
			`If none of that applies, run \`sh ${CHECK_SH} --ack\` instead. Rules: ${join(SKILL_DIR, "SKILL.md")}`,
			"</hap-reminder>",
		].join("\n");
		return { message: { customType: "hap-reminder", content, display: false } };
	});

	pi.on("agent_before_settle", async (event: any) => {
		if (!pad || !existsSync(pad) || nudged) return;
		const path = pad;
		const problems: string[] = [];
		if (required.length > 0 && touchedAt(path) < runStart) {
			problems.push(...required.map((reason) => `${reason}, and the pad has not been rewritten or confirmed since`));
		}
		problems.push(...(await liveDrift(path)));
		if (problems.length === 0) return;

		nudged = true;
		const content = [
			"<hap-reminder>",
			`Pad check before you finish (${path}):`,
			...problems.map((problem) => `- ${problem}`),
			`Rewrite the whole pad so it matches reality, or, if nothing on it changed, run \`sh ${CHECK_SH} --ack\`. This is bookkeeping, not new work.`,
			"</hap-reminder>",
		].join("\n");
		return {
			entries: [...event.entries, { type: "custom_message", customType: "hap-nudge", content, display: false }],
			continue: true,
		};
	});

	pi.on("agent_settled", (_event, ctx) => {
		if (!pad || required.length === 0 || touchedAt(pad) >= runStart) return;
		if (ctx.hasUI) ctx.ui.notify(`hap pad may be stale: ${required.join("; ")}.`, "warning");
	});
}
