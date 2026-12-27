import { execFile } from "node:child_process";
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { LocalLinter } from "harper.js";
import { binary } from "harper.js/binary";

const PROOFD = join(import.meta.dirname, "../target/release/proofd");
const PARALLEL_REQUESTS = 4;

export const oneSpaced = (text) => text.replace(/\s+/g, " ").trim();

async function harper(inputs) {
  const linter = new LocalLinter({ binary });
  const correctionsOf = async (input) => {
    const findings = [];
    for (const lint of await linter.lint(input)) {
      const corrections = [];
      for (const suggestion of lint.suggestions()) {
        corrections.push(await linter.applySuggestion(input, lint, suggestion));
      }
      const { start, end } = lint.span();
      findings.push({ start, end, corrections });
    }
    return findings;
  };
  const all = [];
  for (const input of inputs) all.push(await correctionsOf(input));
  return all;
}

async function languageTool(inputs) {
  const separator = "\n\n";
  const response = await fetch("https://api.languagetool.org/v2/check", {
    method: "POST",
    body: new URLSearchParams({ language: "en-US", text: inputs.join(separator) }),
  });
  if (!response.ok) throw new Error(`LanguageTool: ${response.status}`);
  const { matches } = await response.json();
  let start = 0;
  return inputs.map((input) => {
    const from = start;
    start += input.length + separator.length;
    return matches
      .filter(({ offset }) => offset >= from && offset < from + input.length)
      .map(({ offset, length, replacements }) => {
        const at = offset - from;
        const corrections = replacements.map(({ value }) => input.slice(0, at) + value + input.slice(at + length));
        return { start: at, end: at + length, corrections };
      });
  });
}

function proofd(config) {
  return async (inputs) => {
    const configHome = mkdtempSync(join(tmpdir(), "proofd-benchmark-"));
    mkdirSync(join(configHome, "proofd"));
    writeFileSync(join(configHome, "proofd/config.toml"), config);
    const env = { ...process.env, XDG_CONFIG_HOME: configHome };
    const correctionsOf = (input) =>
      new Promise((resolve, reject) => {
        const child = execFile(PROOFD, { env }, (error, stdout, stderr) => {
          if (error) reject(new Error(`proofd: ${oneSpaced(stderr)}`));
          else resolve(stdout.trim() === input ? [] : [{ corrections: [stdout.trim()] }]);
        });
        child.stdin.end(input);
      });
    const all = [];
    let next = 0;
    const worker = async () => {
      while (next < inputs.length) {
        const index = next++;
        all[index] = await correctionsOf(inputs[index]);
      }
    };
    try {
      await Promise.all(Array.from({ length: PARALLEL_REQUESTS }, worker));
    } finally {
      rmSync(configHome, { recursive: true });
    }
    return all;
  };
}

// Each checker returns, for every input, its findings: the corrected texts that each one offers,
// and for a tool that points at a place in the input, where it starts and ends.
export const checkers = {
  "proofd, Claude Sonnet 5.6": proofd('provider = "claude"\nmodel = "claude-sonnet-5-6"\n'),
  "proofd, Qwen3 4B (local)": proofd(
    'provider = "openai-compat"\nbase_url = "http://localhost:9931/v1"\nmodel = "unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M"\n',
  ),
  LanguageTool: languageTool,
  "Harper 3.2.0": harper,
};

const row = (cells) => `| ${cells.join(" | ")} |`;
export const table = (header, rows) => [header, header.map(() => "---"), ...rows].map(row).join("\n");
