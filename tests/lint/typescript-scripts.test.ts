import { expect, test } from "vitest";

import { violation } from "../../plugins/typescript-scripts/index.ts";

test("reports CommonJS and ES module scripts unless allowlisted", () => {
  const allowlist = { "legacy/config.cjs": "Requires require of JSON" };
  expect(violation("scripts/a.cjs", allowlist)).toBe("scripts/a.cjs");
  expect(violation("scripts/a.mjs", allowlist)).toBe("scripts/a.mjs");
  expect(violation("scripts/a.js", allowlist)).toBeUndefined();
  expect(violation("scripts/a.ts", allowlist)).toBeUndefined();
  expect(violation("legacy/config.cjs", allowlist)).toBeUndefined();
});
