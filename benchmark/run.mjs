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

- One run on ${new Date().toISOString().slice(0, 10)}. Model replies can vary between runs.
- ChatGPT wrote the [${results.length} English sentences](sentences.txt). Seven were corrected before the first run.
- An error counts as fixed if any suggestion for it gives an accepted sentence.
  The table shows one accepted sentence for each; [the list](sentences.txt) has them all.
- After a run, two missing accepted answers were added and four debatable sentences were replaced.
  Every tool had missed two of those four, and only proofd had fixed the other two.
  Errors fixed went from 46 to 50 for Claude Sonnet, 44 to 46 for Qwen3 4B, and 29 to 33 for LanguageTool.
  Harper stayed at 17.
- The set is small, English only, and written by an LLM, which may favor tools that use one.
- Qwen3 4B was the 4-bit MLX build of \`qwen/qwen3-4b-2507\`.
- Harper and LanguageTool ran with default settings, LanguageTool through its free public API.
  Its picky mode fixed as many errors but flagged two more correct sentences. Premium wasn't tested.

To repeat it, sign in to \`claude\`, serve \`qwen/qwen3-4b-2507\` from LM Studio, and run:

\`\`\`sh
cargo build --release && cd benchmark && npm install && node run.mjs
\`\`\`
`,
);
