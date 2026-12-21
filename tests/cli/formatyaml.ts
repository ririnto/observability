import assert from "node:assert/strict";
import { mkdtempDisposableSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { argv } from "node:process";
import { describe, test } from "node:test";

import { execa } from "execa";

const run = execa({ timeout: 30_000, stripFinalNewline: false });
const formatter = path.resolve(argv[2]);
const passing = readFileSync(new URL("passing.yaml", import.meta.url), "utf-8");
const comparison = /put numeric literals on the left of ordering comparisons/u;

await describe("formatyaml", { concurrency: 2 }, async () => {
  const tests = [
    test("accepts a merge key and multiline expressions", async () => {
      await run(formatter, [
        "-check",
        path.join(import.meta.dirname, "passing.yaml")
      ]);
    })
  ];

  for (const [name, source, diagnostic] of [
    [
      "block scalar",
      passing.replace("description: |-", "description: |"),
      /use \|- for a multiline scalar/u
    ],
    [
      "PromQL comparison",
      passing.replace("0 < requests_total", "requests_total > 0"),
      comparison
    ],
    [
      "scalar anchor",
      "summary: &summary Requests detected\n",
      /use an anchor on a mapping with a merge key/u
    ],
    [
      "math comparison",
      passing.replace(
        `(-0.5 <= \${latency result})`,
        `(\${latency result} >= -0.5)`
      ),
      comparison
    ]
  ] as const) {
    tests.push(
      test(name, async () => {
        using dir = mkdtempDisposableSync(path.join(tmpdir(), "formatyaml-"));
        const file = path.join(dir.path, "rule.yaml");
        writeFileSync(file, source);
        await assert.rejects(run(formatter, ["-check", file]), {
          exitCode: 1,
          stderr: diagnostic
        });
      })
    );
  }

  for (const [name, source, diagnostic] of [
    [
      "multiple documents",
      "expr: 0 < up\n---\nexpr: 0 < requests_total\n",
      /expected one YAML mapping document/u
    ],
    [
      "duplicate keys",
      "expr: 0 < up\nexpr: 0 < requests_total\n",
      /mapping key "expr" already defined/u
    ]
  ] as const) {
    for (const mode of ["check", "rewrite"]) {
      tests.push(
        test(`${mode} preserves invalid input with ${name}`, async () => {
          using dir = mkdtempDisposableSync(path.join(tmpdir(), "formatyaml-"));
          const file = path.join(dir.path, "rule.yaml");
          writeFileSync(file, source);
          await assert.rejects(
            run(formatter, mode === "check" ? ["-check", file] : [file]),
            { exitCode: 1, stderr: diagnostic }
          );
          assert.equal(readFileSync(file, "utf-8"), source);
        })
      );
    }
  }

  tests.push(
    test("rewrites expressions and passes the style check", async () => {
      using dir = mkdtempDisposableSync(path.join(tmpdir(), "formatyaml-"));
      const file = path.join(dir.path, "rule.yaml");
      writeFileSync(
        file,
        readFileSync(new URL("generate.yaml", import.meta.url))
      );
      await run(formatter, [file]);
      await run(formatter, ["-check", file]);
      assert.equal(
        readFileSync(file, "utf-8"),
        readFileSync(new URL("expected.yaml.txt", import.meta.url), "utf-8")
      );
    })
  );
  await Promise.all(tests);
});
