// billion-context's native OpenCode plugin. OpenCode 2.x can't load the bare package
// name (billion-context#3976), so re-export its plugin entry from the copy Pi installs
// from its npm:billion-context pin in shared/config/pi/settings.json. Don't run
// `bili plugin install opencode`: it rewrites this config with machine-specific paths.
import { homedir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

const piAgentDir = process.env.PI_CODING_AGENT_DIR || join(homedir(), ".pi/agent");
const entry = join(piAgentDir, "npm/node_modules/billion-context/dist/agent/opencode-native.js");
const mod = await import(pathToFileURL(entry).href);

export default mod.default;
