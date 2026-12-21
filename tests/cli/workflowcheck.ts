import assert from "node:assert/strict";
import {
  copyFileSync,
  mkdirSync,
  mkdtempDisposableSync,
  writeFileSync
} from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { argv, env } from "node:process";
import { describe, test } from "node:test";

import { execa } from "execa";

const checker = path.resolve(argv[2]);
const { stdout } = await execa("git", ["rev-parse", "--local-env-vars"], {
  timeout: 30_000
});
const local = new Set(stdout.trim().split("\n"));
const run = execa({
  timeout: 30_000,
  stripFinalNewline: false,
  extendEnv: false,
  env: Object.fromEntries(
    Object.entries(env).filter(([key]) => !local.has(key))
  )
});
const check = async (file: string) => await run(checker, [path.dirname(file)]);
const action = ".github/actions/sample/action.yaml";
const workflow = ".github/workflows/sample.yaml";

await describe("workflowcheck", { concurrency: 2 }, async () => {
  const indexCases =
    test("distinguishes HEAD, staged input, worktree and index metadata", async () => {
      using dir = mkdtempDisposableSync(path.join(tmpdir(), "workflowcheck-"));
      const git = async (...args: string[]) =>
        await run("git", args, { cwd: dir.path });
      const metadata = path.join(dir.path, action);
      const file = path.join(dir.path, workflow);
      mkdirSync(path.dirname(file), { recursive: true });
      mkdirSync(path.dirname(metadata), { recursive: true });
      writeFileSync(metadata, "inputs: {empty: {default: null}}\n");
      const source =
        "jobs: {sample: {steps: [{uses: ./.github/actions/sample, with: {empty: 'null'}}]}}\n";
      writeFileSync(file, source);
      await git("init", "--quiet", "--template=");
      await git("add", ".github");
      const tree = await git("write-tree");
      const { stdout: revision } = await git(
        "-c",
        "user.name=Fixture",
        "-c",
        "user.email=fixture@example.invalid",
        "commit-tree",
        tree.stdout.trim(),
        "-m",
        "Record workflow fixture"
      );
      const commit = revision.trim();
      await git("update-ref", "HEAD", commit);
      assert.partialDeepStrictEqual(await check(file), {
        stdout: "",
        stderr: ""
      });

      writeFileSync(file, source.replace("'null'", "null"));
      await git("add", "--", workflow);
      await assert.rejects(check(file), {
        exitCode: 1,
        stdout: "",
        stderr: `${file}:1: R35 ./.github/actions/sample empty [omit-input]: omit this input (documented default "" at ${commit}:${action})\n`
      });

      writeFileSync(metadata, "name: Working copy only\n");
      const review = (location: string) => ({
        stdout: `${file}:1: ./.github/actions/sample left to review: local action metadata differs from the workflow revision in the ${location} or cannot be verified\n`,
        stderr: ""
      });
      assert.partialDeepStrictEqual(await check(file), review("worktree"));
      await git("add", "--", action);
      await git("restore", "--source=HEAD", "--worktree", "--", action);
      assert.partialDeepStrictEqual(await check(file), review("index"));
    });

  const remoteCases =
    test("checks remote use sites without flagging provenance or container digests", async () => {
      using dir = mkdtempDisposableSync(path.join(tmpdir(), "workflowcheck-"));
      const file = path.join(dir.path, workflow);
      mkdirSync(path.dirname(file), { recursive: true });
      copyFileSync(new URL("refs.yaml", import.meta.url), file);
      const advice =
        "use a versioned release tag such as @v6, not a commit SHA or branch";
      const pin = "actions/checkout@0123456789abcdef0123456789abcdef01234567";
      await assert.rejects(check(file), {
        exitCode: 1,
        stdout: "",
        stderr: [
          `${file}:8: owner/project/.github/workflows/build.yml@main: ${advice}`,
          `${file}:17: ${pin}: ${advice}`,
          `${file}:18: ${pin}: ${advice}`,
          ""
        ].join("\n")
      });
    });
  await Promise.all([indexCases, remoteCases]);
});
