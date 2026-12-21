import { defineConfig } from "oxlint";
import core from "ultracite/oxlint/core";

export default defineConfig({
  extends: [core],
  // The layout check verifies this symlink to .claude/skills.
  ignorePatterns: [".agents/skills/**"],
  jsPlugins: ["./plugins/typescript-scripts/index.ts"],
  options: { typeAware: true, typeCheck: true },
  rules: {
    "no-continue": "error",
    "no-void": "error",
    "typescript-scripts/no-cjs-mjs": ["error", { allow: {} }]
  }
});
