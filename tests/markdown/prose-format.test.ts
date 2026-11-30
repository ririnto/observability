import { readFileSync } from "node:fs";

import { applyFixes } from "markdownlint";
import { lint } from "markdownlint/sync";
import { expect, test } from "vitest";

import proseFormat from "../../rules/prose-format.ts";

const lintFixture = (name: string) => {
  const markdown = readFileSync(
    new URL(`fixtures/prose-format/${name}.md.txt`, import.meta.url),
    "utf-8"
  );
  const { markdown: errors = [] } = lint({
    config: { "docs/prose-format": true },
    customRules: [proseFormat],
    strings: { markdown }
  });
  return { errors, markdown };
};

test("the copied prose rule reports sentence and clause joins", () => {
  const valid = lintFixture("valid");
  expect(valid.errors).toEqual([]);

  const invalid = lintFixture("invalid");
  const proseErrors = invalid.errors.filter(({ ruleNames }) =>
    ruleNames.includes("docs/prose-format")
  );
  expect(
    proseErrors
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
  expect(applyFixes(invalid.markdown, proseErrors)).toBe(invalid.markdown);
});
