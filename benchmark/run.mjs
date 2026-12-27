import { execFile } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { LocalLinter } from "harper.js";
import { binary } from "harper.js/binary";

const HERE = import.meta.dirname;
const PROOFD = join(HERE, "../target/release/proofd");
const PARALLEL_REQUESTS = 4;

const oneSpaced = (text) => text.replace(/\s+/g, " ").trim();

const cases = readFileSync(join(HERE, "sentences.txt"), "utf8")
  .trim()
  .split("\n")
  .map((line) => {
    const marked = line.match(/^(.*)\[(.*)\](.*)$/);
    if (!marked) return { input: line, accepted: [] };
    const [, before, options, after] = marked;
    const [input, ...accepted] = options
      .split("|")
      .map((option) => oneSpaced(before + option + after));
    return { input, accepted };
  });
const inputs = cases.map(({ input }) => input);

async function harper() {
  const linter = new LocalLinter({ binary });
  const correctionsOf = async (input) => {
    const corrections = [];
    for (const lint of await linter.lint(input)) {
      const suggestions = lint.suggestions();
      if (suggestions.length === 0) corrections.push(input);
      for (const suggestion of suggestions) {
        corrections.push(await linter.applySuggestion(input, lint, suggestion));
      }
    }
    return corrections;
  };
  const all = [];
  for (const input of inputs) all.push(await correctionsOf(input));
  return all;
}

async function languageTool() {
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
      .flatMap(({ offset, length, replacements }) => {
        const at = offset - from;
        const values = replacements.length ? replacements.map(({ value }) => value) : [input.slice(at, at + length)];
        return values.map((value) => input.slice(0, at) + value + input.slice(at + length));
      });
  });
}

function proofd(config) {
  return async () => {
    const configHome = mkdtempSync(join(tmpdir(), "proofd-benchmark-"));
    mkdirSync(join(configHome, "proofd"));
    writeFileSync(join(configHome, "proofd/config.toml"), config);
    const env = { ...process.env, XDG_CONFIG_HOME: configHome };
    const correctionsOf = (input) =>
      new Promise((resolve) => {
        const child = execFile(PROOFD, { env }, (error, stdout, stderr) => {
          if (error) resolve([`error: ${oneSpaced(stderr)}`]);
          else resolve(stdout.trim() === input ? [] : [stdout.trim()]);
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
    await Promise.all(Array.from({ length: PARALLEL_REQUESTS }, worker));
    rmSync(configHome, { recursive: true });
    return all;
  };
}

const checkers = {
  "proofd, Claude Sonnet": proofd('provider = "claude"\nmodel = "sonnet"\n'),
  "proofd, Qwen3 4B (local)": proofd(
    'provider = "openai-compat"\nbase_url = "http://localhost:1234/v1"\nmodel = "qwen/qwen3-4b-2507"\n',
  ),
  LanguageTool: languageTool,
  "Harper 3.2.0": harper,
};

const names = Object.keys(checkers);
const corrections = await Promise.all(Object.values(checkers).map((check) => check()));

const results = cases.map(({ input, accepted }, i) => {
  const hasError = accepted.length > 0;
  const verdicts = corrections.map((byChecker) => {
    const offered = byChecker[i];
    const isRight = hasError
      ? offered.some((correction) => accepted.includes(oneSpaced(correction)))
      : offered.length === 0;
    if (isRight) return "✓";
    if (offered.length === 0) return "missed";
    return offered[0] === input ? "flagged, no suggestion" : offered[0];
  });
  return { input, accepted, hasError, verdicts };
});
const withError = results.filter(({ hasError }) => hasError);
const correct = results.filter(({ hasError }) => !hasError);

const row = (cells) => `| ${cells.join(" | ")} |`;
const table = (header, rows) => [header, header.map(() => "---"), ...rows].map(row).join("\n");
const score = (group, checker) =>
  `${group.filter(({ verdicts }) => verdicts[checker] === "✓").length} of ${group.length}`;
const allRight = ({ verdicts }) => verdicts.every((verdict) => verdict === "✓");
const withChangeInBold = (input, correction) => {
  const before = input.split(" ");
  const after = correction.split(" ");
  let start = 0;
  while (start < after.length && after[start] === before[start]) start++;
  let end = after.length;
  while (end > start && before.length - after.length + end > start && after[end - 1] === before[before.length - after.length + end - 1]) end--;
  if (start === end) return correction;
  return [...after.slice(0, start), `**${after.slice(start, end).join(" ")}**`, ...after.slice(end)].join(" ");
};
const withCorrection = ({ input, accepted: [correction] }) =>
  correction ? `${input}<br>→ ${withChangeInBold(input, correction)}` : input;
const differences = (group) =>
  table(
    ["Sentence", ...names],
    group.filter((result) => !allRight(result)).map((result) => [withCorrection(result), ...result.verdicts]),
  );

writeFileSync(
  join(HERE, "results.md"),
  `# proofd compared with LanguageTool and Harper

${table(
  ["", "Errors fixed", "Correct sentences left alone"],
  names.map((name, checker) => [name, score(withError, checker), score(correct, checker)]),
)}

## Errors

All four fixed ${withError.filter(allRight).length} of the ${withError.length}. They differed on the rest:

${differences(withError)}

## Correct sentences

All four left ${correct.filter(allRight).length} of the ${correct.length} alone. They differed on the rest:

${differences(correct)}

## Method

- One run on ${new Date().toISOString().slice(0, 10)}. Model replies can vary between runs.
- ChatGPT wrote the [${results.length} English sentences](sentences.txt). Seven were corrected before the first run.
- An error counts as fixed if any suggestion for it gives an accepted sentence.
  The table shows one accepted sentence for each; [the list](sentences.txt) has them all.
- After a run, two missing accepted answers were added and four debatable sentences were replaced.
- Harper and LanguageTool ran with default settings, LanguageTool through its free public API.
  Its picky mode fixed as many errors but flagged two more correct sentences. Premium wasn't tested.

To repeat it, sign in to \`claude\`, serve \`qwen/qwen3-4b-2507\` from LM Studio, and run:

\`\`\`sh
cargo build --release && cd benchmark && npm install && node run.mjs
\`\`\`
`,
);
