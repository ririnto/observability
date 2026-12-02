import { readFileSync } from "node:fs";

import type { Rule } from "markdownlint";
import { applyFixes } from "markdownlint";
import { lint } from "markdownlint/sync";
import { expect, test } from "vitest";

import noBoxDrawing from "../../rules/no-box-drawing.ts";
import noEmDash from "../../rules/no-em-dash.ts";
import proseFormat from "../../rules/prose-format.ts";

const lintFixture = (rule: Rule, markdown: string) =>
  lint({
    config: {
      default: rule === proseFormat,
      ...Object.fromEntries(rule.names.map((name) => [name, true]))
    },
    customRules: [rule],
    strings: { markdown }
  }).markdown ?? [];

test("reports the first box character and accepts an ASCII tree", () => {
  const markdown =
    "```text\n+-- root\n|   child\n\u{1F600} \u2500\u257F\n```\n";
  const errors = lintFixture(noBoxDrawing, markdown);
  expect(errors).toMatchObject([
    {
      errorRange: [4, 1],
      fixInfo: null,
      lineNumber: 4,
      ruleNames: ["docs/no-box-drawing"]
    }
  ]);
  expect(applyFixes(markdown, errors)).toBe(markdown);
});

test.each([
  ["Read the guide \u2014 then run the check.\n", [[1, 16]]],
  ["Read the guide, then run the check.\n", []],
  ["# A heading \u2014 an example\n", []],
  ['> A quoted \u2014 phrase.\n\n"An exact \u2014 quotation."\n', []],
  ["Use `input \u2014 output` here.\n", []],
  ["Use <code>input \u2014 output</code> here.\n", [[1, 17]]],
  ["```text\nInput \u2014 output\n```\n", []],
  ["Use [the guide](https://example.org/a\u2014b).\n", []],
  [
    "\u2014 outside quotes.\n\n> [!NOTE]\n> Alert \u2014 text.\n",
    [
      [1, 1],
      [4, 9]
    ]
  ]
])("checks em-dash locations in %j", (markdown, locations) => {
  const errors = lintFixture(noEmDash, markdown);
  expect(
    errors.map(({ errorRange, lineNumber }) => [lineNumber, errorRange?.[0]])
  ).toEqual(locations);
  expect(applyFixes(markdown, errors)).toBe(markdown);
});

const readProse = (name: string) =>
  readFileSync(
    new URL(`fixtures/prose-format/${name}.md.txt`, import.meta.url),
    "utf-8"
  );

test("the copied prose rule reports sentence and clause joins", () => {
  expect(lintFixture(proseFormat, readProse("valid"))).toEqual([]);

  const markdown = readProse("invalid");
  const errors = lintFixture(proseFormat, markdown).filter(({ ruleNames }) =>
    ruleNames.includes("docs/prose-format")
  );
  expect(
    errors
      .map(({ errorDetail, lineNumber }) => [lineNumber, errorDetail] as const)
      .toSorted(([first], [second]) => first - second)
  ).toEqual(
    [1, 3, 5, 7, 9, 12, 14, 16].map((line) => [
      line,
      line === 7 || line === 16
        ? "Do not join prose with semicolons."
        : "Put each sentence on its own source line."
    ])
  );
  expect(applyFixes(markdown, errors)).toBe(markdown);
});
