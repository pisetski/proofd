import { execFile, execFileSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { cpus, loadavg, tmpdir, totalmem } from "node:os";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { table } from "./checkers.mjs";
import { parseTexts } from "./score-text.mjs";

const HERE = import.meta.dirname;
const PROOFD = join(HERE, "../target/release/proofd");
const SESSION_DELETION = "proofd --forget-opencode-sessions";

const sentences = readFileSync(join(HERE, "sentences.txt"), "utf8")
  .split("\n")
  .filter((line) => line.includes("["))
  .map((line) => line.replace(/\[(.*?)\|.*\]/, "$1"));
const paragraphs = parseTexts(readFileSync(join(HERE, "texts.txt"), "utf8"))
  .map(({ text }) => text)
  .toSpliced(2, 1);
const longTexts = [0, 1, 2].map((start) =>
  [...paragraphs.slice(start), ...paragraphs.slice(0, start)].join("\n\n"),
);

let standInReply;
const standIn = createServer((request, response) => {
  request.resume().on("end", () => {
    const chunk = (delta, finish_reason) =>
      `data: ${JSON.stringify({ id: "1", object: "chat.completion.chunk", choices: [{ index: 0, delta, finish_reason }] })}\n\n`;
    response.writeHead(200, { "Content-Type": "text/event-stream" });
    response.end(`${chunk({ role: "assistant", content: standInReply }, null)}${chunk({}, "stop")}data: [DONE]\n\n`);
  });
});
await new Promise((listening) => standIn.listen(0, "127.0.0.1", listening));
const opencodeWithStandIn = {
  provider: {
    "stand-in": {
      npm: "@ai-sdk/openai-compatible",
      options: { baseURL: `http://127.0.0.1:${standIn.address().port}/v1`, apiKey: "stand-in" },
      models: { m: {} },
    },
  },
};

const isDeletingSession = () => {
  try {
    execFileSync("pgrep", ["-f", SESSION_DELETION]);
    return true;
  } catch {
    return false;
  }
};

async function secondsPerText(config, texts) {
  const configHome = mkdtempSync(join(tmpdir(), "proofd-timing-"));
  for (const app of ["proofd", "opencode"]) mkdirSync(join(configHome, app));
  writeFileSync(join(configHome, "proofd/config.toml"), config);
  writeFileSync(join(configHome, "opencode/opencode.json"), JSON.stringify(opencodeWithStandIn));
  const env = { ...process.env, XDG_CONFIG_HOME: configHome };
  const all = [];
  for (const text of texts) {
    standInReply = text;
    const start = performance.now();
    await new Promise((resolve, reject) => {
      const child = execFile(PROOFD, { env }, (error) => (error ? reject(error) : resolve()));
      child.stdin.end(text);
    });
    all.push((performance.now() - start) / 1000);
    console.log(config.match(/model = "(.*)"/)[1], all.at(-1).toFixed(2));
    while (isDeletingSession()) await sleep(100);
  }
  rmSync(configHome, { recursive: true });
  return all;
}

const [warmUp, ...measured] = sentences;
const twenty = [warmUp, ...measured.slice(0, 20)];
const ten = [warmUp, ...measured.slice(0, 10)];
const qwen =
  'provider = "openai-compat"\nbase_url = "http://localhost:9931/v1"\nmodel = "unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M"\n';
const cases = [
  ["Qwen3 4B in llama.cpp, one sentence", qwen, twenty],
  [`Qwen3 4B in llama.cpp, ${longTexts[0].length.toLocaleString("en-US")} characters`, qwen, [warmUp, ...longTexts]],
  ["OpenCode without a model, one sentence", 'provider = "opencode"\nmodel = "stand-in/m"\n', ten],
  ["Claude Sonnet through Claude Code, one sentence", 'provider = "claude"\nmodel = "sonnet"\n', ten],
  ["GPT-6-Luna through Codex, one sentence", 'provider = "codex"\nmodel = "gpt-6-luna"\n', ten],
  ["GLM-5.3 Flash through OpenCode, one sentence", 'provider = "opencode"\nmodel = "opencode/glm-5.3-flash#low"\n', ten],
];
const { build_info: llamaVersion } = await (await fetch("http://localhost:9931/props")).json();
const loadBefore = loadavg()[0].toFixed(1);
const rows = [];
for (const [name, config, texts] of cases) {
  const seconds = (await secondsPerText(config, texts)).slice(1).sort((a, b) => a - b);
  const middle = seconds.length / 2;
  const median = (seconds[Math.floor(middle)] + seconds[Math.ceil(middle) - 1]) / 2;
  rows.push([name, seconds.length, `${median.toFixed(2)} s`, `${seconds[0].toFixed(2)}–${seconds.at(-1).toFixed(2)} s`]);
}
standIn.close();

const output = (command, ...args) => execFileSync(command, args, { encoding: "utf8" }).trim();
writeFileSync(
  join(HERE, "timing-results.md"),
  `# Time per correction

${table(["", "Runs", "Median", "Range"], rows)}

## Method

**What is timed.** The \`proofd\` command from start to exit, with the text on its input.
This includes starting the command-line tool, the network, the model, and proofd's checks of the reply.
It doesn't include the app reading the clipboard and showing the card.

**Texts.** The sentences are the first with an error in the [sentence benchmark](sentences.txt).
The long text is 17 of the 18 [longer texts](texts.txt), just under the 4,000-character limit.
Their order changes in each run, so the server can't reuse its work on the last one.

**Runs.** One at a time, after a warm-up run that isn't counted.
The warm-up leaves proofd's prompt in the local server's cache, as in normal use.
After each OpenCode run, the script waits until proofd has deleted the session.

**OpenCode without a model.** A local server stands in for the model and returns the text at once.
The result is the time that proofd and OpenCode add to a model's own.

**Settings.** The ones in the [guide](../docs/guide.md#change-the-model), including low reasoning for Codex and GLM-5.3 Flash.
Qwen3 4B was \`unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M\`, and \`sonnet\` was Claude Sonnet 5.6.

**System.** ${cpus()[0].model} with ${totalmem() / 2 ** 30} GB of memory, macOS ${output("sw_vers", "-productVersion")}, load average ${loadBefore} at the start.
Claude Code ${output("claude", "--version").split(" ")[0]}, Codex ${output("codex", "--version").split(" ")[1]}, OpenCode ${output("opencode", "--version").split(" ").at(-1).replace("v", "")}, and llama.cpp ${llamaVersion}.

**Limitations.** These are results from one session on ${new Date().toISOString().slice(0, 10)}.
Cloud models vary with the network, the provider's load, and the time of day.
With so few runs, the range doesn't show how slow a rare request can be.
The local model's time depends on the number of tokens, so other texts of the same length can take longer.
Other apps were open, which can slow it down.

## Reproduction

Sign in to \`claude\`, \`codex\`, and \`opencode\`, [start the local model](../docs/guide.md#set-up-a-local-model), and run:

\`\`\`sh
cargo build --release && cd benchmark && npm install && node timing.mjs
\`\`\`

This makes 11 requests to each of your three accounts.
`,
);
