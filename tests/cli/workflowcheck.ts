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

const run = execa({ timeout: 30_000, stripFinalNewline: false });
const checker = path.resolve(argv[2]);
const { stdout } = await run("git", ["rev-parse", "--local-env-vars"]);
const local = new Set(stdout.trim().split("\n"));
const environment = Object.fromEntries(
  Object.entries(env).filter(([key]) => !local.has(key))
);
const action = ".github/actions/sample/action.yaml";
const workflow = ".github/workflows/sample.yaml";

await describe("workflowcheck", { concurrency: 2 }, () => {
  void test("distinguishes HEAD, staged input, worktree and index metadata", async () => {
    using dir = mkdtempDisposableSync(path.join(tmpdir(), "workflowcheck-"));
    const options = { cwd: dir.path, extendEnv: false, env: environment };
    const git = async (...args: string[]) => await run("git", args, options);
    const check = async () =>
      await run(checker, [path.dirname(workflow)], options);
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
    assert.partialDeepStrictEqual(await check(), { stdout: "", stderr: "" });

    writeFileSync(file, source.replace("'null'", "null"));
    await git("add", "--", workflow);
    await assert.rejects(check(), {
      exitCode: 1,
      stdout: "",
      stderr: `${workflow}:1: R35 ./.github/actions/sample empty [omit-input]: omit this input (documented default "" at ${commit}:${action})\n`
    });

    writeFileSync(metadata, "name: Working copy only\n");
    const review = (location: string) => ({
      stdout: `${workflow}:1: ./.github/actions/sample left to review: local action metadata differs from the workflow revision in the ${location} or cannot be verified\n`,
      stderr: ""
    });
    assert.partialDeepStrictEqual(await check(), review("worktree"));
    await git("add", "--", action);
    await git("restore", "--source=HEAD", "--worktree", "--", action);
    assert.partialDeepStrictEqual(await check(), review("index"));
  });

  void test("checks remote use sites without flagging provenance or container digests", async () => {
    using dir = mkdtempDisposableSync(path.join(tmpdir(), "workflowcheck-"));
    const file = path.join(dir.path, workflow);
    mkdirSync(path.dirname(file), { recursive: true });
    copyFileSync(new URL("refs.yaml", import.meta.url), file);
    const advice =
      "use a versioned release tag such as @v6, not a commit SHA or branch";
    const pin = "actions/checkout@0123456789abcdef0123456789abcdef01234567";
    await assert.rejects(
      run(checker, [path.dirname(workflow)], {
        cwd: dir.path,
        extendEnv: false,
        env: environment
      }),
      {
        exitCode: 1,
        stdout: "",
        stderr: [
          `${workflow}:8: owner/project/.github/workflows/build.yml@main: ${advice}`,
          `${workflow}:17: ${pin}: ${advice}`,
          `${workflow}:18: ${pin}: ${advice}`,
          ""
        ].join("\n")
      }
    );
  });
});
