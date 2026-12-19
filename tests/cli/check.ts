import { mkdtempDisposable } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { env, execPath } from "node:process";

import { execa } from "execa";

await using scratch =
  env.OBSERVABILITY_TOOL_DIR === undefined
    ? await mkdtempDisposable(path.join(tmpdir(), "observability-cli-"))
    : null;
const directory = env.OBSERVABILITY_TOOL_DIR ?? scratch?.path;
if (directory === undefined) {
  throw new Error("The Go checker directory is unavailable.");
}
if (scratch !== null) {
  await execa(
    "go",
    ["build", "-o", `${directory}/`, "./cmd/formatyaml", "./cmd/workflowcheck"],
    {
      env: { CGO_ENABLED: "0" },
      stdio: "inherit"
    }
  );
}
for (const result of await Promise.allSettled(
  ["formatyaml", "workflowcheck"].map(
    async (tool) =>
      await execa(
        execPath,
        [`tests/cli/${tool}.ts`, path.join(directory, tool)],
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
