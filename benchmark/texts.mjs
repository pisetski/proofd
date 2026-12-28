import { readFileSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { checkers, table } from "./checkers.mjs";
import { FIXED, parseTexts, scoreText } from "./score-text.mjs";

const HERE = import.meta.dirname;
const texts = parseTexts(readFileSync(join(HERE, "texts.txt"), "utf8"));
const groups = [...new Set(texts.map(({ group }) => group))];
const names = Object.keys(checkers);
const findings = await Promise.all(
  Object.values(checkers).map((check) => check(texts.map(({ text }) => text))),
);
const scores = findings.map((byText) => texts.map((text, i) => scoreText(text, byText[i])));

const inGroup = (group) => (_, i) => texts[i].group === group;
const errorsFixed = (byText) => {
  const verdicts = byText.flatMap((score) => score.verdicts);
  return `${verdicts.filter((verdict) => verdict === FIXED).length} of ${verdicts.length}`;
};
const differences = texts.flatMap(({ errors }, i) =>
  errors
    .map(({ wrong, accepted }, error) => [
      `${wrong}<br>→ ${accepted[0]}`,
      ...scores.map((byText) => byText[i].verdicts[error]),
    ])
    .filter(([, ...verdicts]) => verdicts.some((verdict) => verdict !== FIXED)),
);
const otherChanges = scores.flatMap((byText, checker) =>
  byText.flatMap(({ otherChanges }) => otherChanges.map(([from, to]) => [names[checker], from, to])),
);

const errorCount = texts.flatMap(({ errors }) => errors).length;
writeFileSync(
  join(HERE, "texts-results.md"),
  `# proofd compared with LanguageTool and Harper

This benchmark uses longer texts with several errors. A second one uses [single sentences](results.md).

${table(
  ["", "Errors fixed", ...groups, "Texts with other changes"],
  names.map((name, checker) => [
    name,
    errorsFixed(scores[checker]),
    ...groups.map((group) => errorsFixed(scores[checker].filter(inGroup(group)))),
    `${scores[checker].filter((score) => score.otherChanges.length > 0).length} of ${texts.length}`,
  ]),
)}

## Errors

All four fixed ${errorCount - differences.length} of the ${errorCount}. They differed on the rest:

${table(["Error", ...names], differences)}

## Other changes

${table(["Tool", "Original", "Change"], otherChanges)}

LanguageTool and Harper only suggest changes, while proofd applies them.
"Introduced me as" is also correct, but wasn't an accepted answer.

## Method

**Data.** GPT-6.3 Astra wrote the [${texts.length} English texts](texts.txt), ${texts.filter(({ errors }) => errors.length > 0).length} with errors and ${texts.filter(({ errors }) => errors.length === 0).length} without,
and Gemini 4 Carbon reviewed them.
The texts and accepted corrections were fixed before any tool ran.

**Scoring.** An error counts as fixed if any suggestion for it gives an accepted correction.
Suggestions that give none, and flags outside the listed errors, count as other changes.

**Settings.** Same as in the [sentence benchmark](results.md#method).

**Limitations.** These are results from one run on ${new Date().toISOString().slice(0, 10)}, and model replies vary.
Only English was measured.
The set is small, so a one-error difference isn't meaningful.
The texts were written by an LLM, which may favor tools that use one.

## Reproduction

Follow the steps in the [sentence benchmark](results.md#reproduction), but run \`node texts.mjs\`.
`,
);
