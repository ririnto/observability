import {
  mkdirSync,
  mkdtempDisposableSync,
  readFileSync,
  writeFileSync
} from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";

import type { Rule } from "markdownlint";
import { applyFixes } from "markdownlint";
import { lint } from "markdownlint/sync";
import { expect, test } from "vitest";

import linksResolve from "../../rules/links-resolve.ts";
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

const linkTest = test.extend("scratch", ({ task }, { onCleanup }) => {
  const dir = mkdtempDisposableSync(
    path.join(tmpdir(), `observability-links-${task.id}-`)
  );
  onCleanup(() => {
    dir.remove();
  });
  mkdirSync(path.join(dir.path, "docs"));
  return dir.path;
});
const linkFixture = {
  "README.md":
    "# Guide\n\n[ok](docs/design.md#inputs)\n[missing](docs/none.md)\n[anchor](docs/design.md#absent)\n[dir](docs/)\n[file](docs/design.md/)\n[self](#guide)\n[web](https://example.org)\n\n```md\n[ignored](missing.md)\n```\n",
  "docs/design.md": "# Design\n\n## Inputs\n"
};

linkTest.concurrent(
  "reports relative links and anchors that do not resolve",
  ({ scratch, expect: verify }) => {
    for (const [file, contents] of Object.entries(linkFixture)) {
      writeFileSync(path.join(scratch, file), contents);
    }
    const results = lint({
      config: { default: false, "docs/links-resolve": true },
      customRules: [linksResolve],
      files: [path.join(scratch, "README.md")]
    });
    const errors = Object.entries(results).flatMap(([file, fileErrors]) =>
      fileErrors.map(({ lineNumber, ruleNames, errorDetail }) => [
        path.basename(file),
        lineNumber,
        ruleNames[0],
        errorDetail
      ])
    );
    verify(errors).toEqual([
      ["README.md", 4, "docs/links-resolve", "docs/none.md does not exist"],
      [
        "README.md",
        5,
        "docs/links-resolve",
        "docs/design.md has no heading absent"
      ],
      [
        "README.md",
        7,
        "docs/links-resolve",
        "docs/design.md/ is not a directory"
      ]
    ]);
  }
);

linkTest.concurrent(
  "resolves Markdown syntax and reports malformed destinations without crashing",
  ({ scratch, expect: verify }) => {
    const source = path.join(scratch, "syntax.md");
    writeFileSync(
      source,
      [
        "# Reference",
        "",
        "[code](<docs/guide (v2).md#read-the-api>)",
        "[reference][setext]",
        "[duplicate](docs/design.md?plain=1#usage-1)",
        "[top](#top)",
        "[external](//example.org/path)",
        "[bad](docs/%xx.md)",
        "![image][missing-image]",
        "",
        "[missing-image]: missing.png",
        "[setext]: <docs/guide (v2).md#next-steps>",
        "",
        "<!-- [ignored](missing.md) -->"
      ].join("\n")
    );
    writeFileSync(
      path.join(scratch, "docs/guide (v2).md"),
      "# Read the `API`\n\nNext steps\n----------\n"
    );
    writeFileSync(
      path.join(scratch, "docs/design.md"),
      "# Usage\n\n## Usage\n"
    );
    const findings = lint({
      config: { default: false, "docs/links-resolve": true },
      customRules: [linksResolve],
      files: [source]
    });
    verify(
      Object.values(findings)
        .flat()
        .map(({ lineNumber, errorDetail }) => [lineNumber, errorDetail])
    ).toEqual([
      [8, "docs/%xx.md contains invalid URL encoding"],
      [11, "missing.png does not exist"]
    ]);
  }
);
