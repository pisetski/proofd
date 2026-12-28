import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { checkers, oneSpaced, table } from "./checkers.mjs";

const HERE = import.meta.dirname;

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

const names = Object.keys(checkers);
const corrections = await Promise.all(
  Object.values(checkers).map(async (check) =>
    (await check(inputs)).map((findings, i) =>
      findings.flatMap(({ corrections }) => (corrections.length ? corrections : [inputs[i]])),
    )),
);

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
  `# Single sentences

The main benchmark uses [longer texts with several errors](texts-results.md).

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

**Data.** ChatGPT wrote the [${results.length} English sentences](sentences.txt), ${withError.length} with an error and ${correct.length} correct.
Seven were corrected before the first run.

**Scoring.** An error counts as fixed if any suggestion for it gives an accepted sentence.
The table shows one accepted sentence per error; the [list](sentences.txt) has them all.

**Settings.** Qwen3 4B was \`unsloth/Qwen3-4B-Instruct-2507-GGUF:Q4_K_M\` in llama.cpp.
Harper and LanguageTool used default settings, LanguageTool through its free public API.
Its picky mode fixed as many errors but flagged two more correct sentences. Premium wasn't tested.

**Revisions.** After an earlier run, four debatable sentences were replaced and two missing accepted answers were added.
This raised Claude Sonnet from 46 to 50, Qwen3 4B from 44 to 46, and LanguageTool from 29 to 33.
Harper stayed at 17.
Later, a prompt line that keeps slang was chosen from five wordings by comparing Qwen3 4B's results on these sentences.
The default local model also moved from LM Studio's MLX build to llama.cpp's GGUF build.

**Limitations.** These are results from one run on ${new Date().toISOString().slice(0, 10)}, and model replies vary.
Only English was measured.
The set is small and written by an LLM, which may favor tools that use one.

## Reproduction

Sign in to \`claude\`, [start the local model](../docs/guide.md#set-up-a-local-model), and run:

\`\`\`sh
cargo build --release && cd benchmark && npm install && node run.mjs
\`\`\`
`,
);
