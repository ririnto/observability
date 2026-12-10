import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

import { expect, test } from "vitest";

const plugin = fileURLToPath(
  new URL("../../plugins/typescript-scripts/index.ts", import.meta.url)
);
const root = fileURLToPath(new URL("../../", import.meta.url));

test("reports CommonJS and ES module scripts unless allowlisted", () => {
  const cwd = mkdtempSync(path.join(tmpdir(), "observability-oxlint-"));
  try {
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
    for (const file of [
      "plain.js",
      "script.ts",
      "legacy.cjs",
      "bad.cjs",
      "bad.mjs"
    ]) {
      writeFileSync(path.join(cwd, file), "Math.abs(1);\n");
    }
    const result = spawnSync(
      path.join(root, "node_modules/.bin/oxlint"),
      ["--format", "json", "."],
      { cwd, encoding: "utf-8" }
    );
    expect(result.error).toBeUndefined();
    expect(result.status, result.stderr).toBe(1);
    const report: unknown = JSON.parse(result.stdout);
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
  } finally {
    rmSync(cwd, { force: true, recursive: true });
  }
});
