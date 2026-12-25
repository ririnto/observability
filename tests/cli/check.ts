import { mkdtempDisposable } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { execPath } from "node:process";

import { execa } from "execa";

await using scratch = await mkdtempDisposable(
  path.join(tmpdir(), "observability-cli-")
);
await execa(
  "go",
  [
    "build",
    "-o",
    `${scratch.path}/`,
    "./cmd/formatyaml",
    "./cmd/workflowcheck"
  ],
  {
    env: { CGO_ENABLED: "0" },
    stdio: "inherit"
  }
);
for (const result of await Promise.allSettled(
  ["formatyaml", "workflowcheck"].map(
    async (tool) =>
      await execa(
        execPath,
        [`tests/cli/${tool}.ts`, path.join(scratch.path, tool)],
        {
          stdio: "inherit"
        }
      )
  )
)) {
  if (result.status === "rejected") {
    throw result.reason;
  }
}
