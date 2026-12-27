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
const failures = findings.flatMap((byText, checker) =>
  byText.flatMap((found) => found.flatMap(({ corrections }) => corrections).filter((text) => text.startsWith("error: ")).map((text) => [names[checker], text])),
);
for (const failure of failures) console.error(...failure);
if (failures.length > 0) process.exit(1);

const errorCount = texts.flatMap(({ errors }) => errors).length;
writeFileSync(
  join(HERE, "texts-results.md"),
  `# Longer texts with several errors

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

## Method

- One run on ${new Date().toISOString().slice(0, 10)}. Model replies can vary between runs.
- GPT-6.3 Astra wrote the [${texts.length} texts](texts.txt) and Gemini 4 Carbon reviewed them.
  They were committed before any of the tools saw them.
- ${texts.filter(({ errors }) => errors.length > 0).length} texts have errors and ${texts.filter(({ errors }) => errors.length === 0).length} are correct.
- An error counts as fixed if any suggestion for it gives an accepted correction.
- Any suggestion that gives no accepted correction counts as another change,
  and so does flagging something that isn't one of the errors.
  LanguageTool and Harper only suggest changes, while proofd applies them.
- "She introduced me as the new neighbor" is also correct, but isn't an accepted answer.
  The texts and answers stay as they were before the run.
- The tools ran with the same settings as in the [sentence benchmark](results.md).
  To repeat it, follow the steps there, but run \`node texts.mjs\`.
`,
);
