export const FIXED = "✓";
const FLAGGED = "flagged, no suggestion";
const words = (text) => text.split(/\s+/).filter(Boolean);

export function parseTexts(file) {
  let group;
  const texts = [];
  for (const block of file.trim().split("\n\n")) {
    if (block.startsWith("# ")) {
      group = block.slice(2);
      continue;
    }
    const lines = block.split("\n");
    const text = lines[0].replace(/^(TEXT|CORRECT): /, "");
    const errors = lines
      .filter((line) => line.startsWith("FIX ("))
      .map((line) => {
        const [wrong, right] = line.slice(line.indexOf("): ") + 3).split(" -> ");
        return { wrong, accepted: right.split(" | ") };
      });
    texts.push({ group, text, errors });
  }
  return texts;
}

function wordDistance(a, b) {
  let previous = Array.from({ length: b.length + 1 }, (_, j) => j);
  for (let i = 1; i <= a.length; i++) {
    const current = [i];
    for (let j = 1; j <= b.length; j++) {
      current[j] = Math.min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
    }
    previous = current;
  }
  return previous[b.length];
}

const everyChoice = (errors) =>
  errors.reduce(
    (choices, { accepted }) => choices.flatMap((choice) => [null, ...accepted].map((option) => [...choice, option])),
    [[]],
  );

const applied = (text, errors, choice) =>
  errors.reduce((result, { wrong }, i) => (choice[i] === null ? result : result.replace(wrong, () => choice[i])), text);

function changedWords(from, to) {
  const [a, b] = [words(from), words(to)];
  let start = 0;
  while (start < Math.min(a.length, b.length) && a[start] === b[start]) start++;
  let end = 0;
  while (end < Math.min(a.length, b.length) - start && a.at(-1 - end) === b.at(-1 - end)) end++;
  const context = Math.max(0, start - 1);
  return [a, b].map((all) => all.slice(context, all.length - Math.max(0, end - 1)).join(" "));
}

// The accepted corrections that explain most of a tool's output are the errors it fixed.
// Undoing a fix must cost all the words it changed, or the tool only got part of it right.
function explain({ text, errors }, output) {
  const outputWords = words(output);
  const distanceOf = (choice) => wordDistance(words(applied(text, errors, choice)), outputWords);
  const fixedCount = (choice) => choice.filter((option) => option !== null).length;
  const [best] = everyChoice(errors)
    .map((choice) => ({ choice, distance: distanceOf(choice) }))
    .sort((a, b) => a.distance - b.distance || fixedCount(a.choice) - fixedCount(b.choice));
  const isFixed = (option, i) => {
    if (option === null) return false;
    const only = errors.map((_, j) => (j === i ? option : null));
    const without = best.choice.map((other, j) => (j === i ? null : other));
    return distanceOf(without) - best.distance === wordDistance(words(text), words(applied(text, errors, only)));
  };
  return {
    fixed: best.choice.map(isFixed),
    otherChange: best.distance > 0 ? changedWords(applied(text, errors, best.choice), output) : null,
  };
}

export function scoreText(textCase, findings) {
  const { text, errors } = textCase;
  const verdicts = errors.map(() => "missed");
  const otherChanges = [];
  for (const { start, end, corrections } of findings) {
    if (corrections.length === 0) {
      const flagged = errors.findIndex(({ wrong }) => {
        const at = text.indexOf(wrong);
        return start < at + wrong.length && end > at;
      });
      if (flagged === -1) otherChanges.push([text.slice(start, end), FLAGGED]);
      else if (verdicts[flagged] !== FIXED) verdicts[flagged] = FLAGGED;
      continue;
    }
    const explained = corrections.map((output) => explain(textCase, output));
    for (const { fixed } of explained) {
      fixed.forEach((isFixed, i) => {
        if (isFixed) verdicts[i] = FIXED;
      });
    }
    if (explained.every(({ otherChange }) => otherChange !== null)) otherChanges.push(explained[0].otherChange);
  }
  return { verdicts, otherChanges };
}
