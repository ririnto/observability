import type { Plugin } from "@oxlint/plugins";

import noCjsMjs from "./no-cjs-mjs.ts";

const plugin = {
  meta: { name: "typescript-scripts" },
  rules: { "no-cjs-mjs": noCjsMjs }
} satisfies Plugin;

export default plugin;
