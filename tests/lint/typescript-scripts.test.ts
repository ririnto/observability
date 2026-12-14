import { mkdtempDisposableSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

import { execa } from "execa";
import { expect, test } from "vitest";

const plugin = fileURLToPath(
  new URL("../../plugins/typescript-scripts/index.ts", import.meta.url)
);
const root = fileURLToPath(new URL("../../", import.meta.url));

test("reports CommonJS and ES module scripts unless allowlisted", async ({
  signal
}) => {
  using directory = mkdtempDisposableSync(
    path.join(tmpdir(), "observability-ultracite-")
  );
  const cwd = directory.path;
  writeFileSync(
    path.join(cwd, ".oxlintrc.json"),
    JSON.stringify({
      jsPlugins: [plugin],
      rules: {
        "typescript-scripts/no-cjs-mjs": [
          "error",
          { allow: { "legacy.cjs": "Requires require of JSON" } }
        ]
      }
    })
  );
  const files = ["plain.js", "script.ts", "legacy.cjs", "bad.cjs", "bad.mjs"];
  for (const file of files) {
    writeFileSync(path.join(cwd, file), "Math.abs(1);\n");
  }
  const result = await execa(
    path.join(root, "node_modules/.bin/ultracite"),
    ["check", "--format=json", ...files],
    { cwd, cancelSignal: signal, reject: false }
  );
  expect(result.exitCode, result.stderr).toBe(1);
  const report: unknown = JSON.parse(
    result.stdout.slice(result.stdout.indexOf("{"))
  );
  if (
    typeof report !== "object" ||
    report === null ||
    !("diagnostics" in report) ||
    !Array.isArray(report.diagnostics)
  ) {
    throw new TypeError("Expected an Oxlint diagnostic report");
  }
  expect(report.diagnostics).toHaveLength(2);
  for (const filename of ["bad.cjs", "bad.mjs"]) {
    expect(report.diagnostics).toContainEqual(
      expect.objectContaining({
        code: "typescript-scripts(no-cjs-mjs)",
        filename,
        severity: "error"
      })
    );
  }
});
