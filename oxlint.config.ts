import { defineConfig } from "oxlint";
import core from "ultracite/oxlint/core";

export default defineConfig({
  extends: [core],
  jsPlugins: ["./plugins/typescript-scripts/index.ts"],
  options: { typeAware: true, typeCheck: true },
  rules: {
    "typescript-scripts/no-cjs-mjs": ["error", { allow: {} }],
    "typescript/no-floating-promises": "error",
    "typescript/no-unsafe-assignment": "warn"
  }
});
