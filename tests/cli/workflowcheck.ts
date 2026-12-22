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
const check = async (file: string) =>
  await run(checker, [path.dirname(file)], { reject: false });
const subjects = (output: string, file: string) =>
  output
    .trimEnd()
    .split("\n")
    .map((line) => {
      const filename = line.slice(0, file.length);
      const diagnostic = line.slice(file.length);
      return filename + diagnostic.split(": ", 2).join(": ");
    });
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
        exitCode: 0,
        stdout: "",
        stderr: ""
      });

      writeFileSync(file, source.replace("'null'", "null"));
      await git("add", "--", workflow);
      const finding = await check(file);
      assert.equal(finding.exitCode, 1);
      assert.equal(finding.stdout, "");
      assert.deepEqual(subjects(finding.stderr, file), [
        `${file}:1: R35 ./.github/actions/sample empty [omit-input]`
      ]);
      assert.ok(finding.stderr.includes(`${commit}:${action}`));

      writeFileSync(metadata, "name: Working copy only\n");
      const checkReview = async (location: "worktree" | "index") => {
        const result = await check(file);
        assert.partialDeepStrictEqual(result, { exitCode: 0, stderr: "" });
        const subject = `${file}:1: ./.github/actions/sample left to review`;
        assert.deepEqual(subjects(result.stdout, file), [subject]);
        assert.ok(result.stdout.slice(subject.length).includes(location));
      };
      await checkReview("worktree");
      await git("add", "--", action);
      await git("restore", "--source=HEAD", "--worktree", "--", action);
      await checkReview("index");
    });

  const remoteCases =
    test("checks remote use sites without flagging provenance or container digests", async () => {
      using dir = mkdtempDisposableSync(path.join(tmpdir(), "workflowcheck-"));
      const file = path.join(dir.path, workflow);
      mkdirSync(path.dirname(file), { recursive: true });
      copyFileSync(new URL("refs.yaml", import.meta.url), file);
      const pin = "actions/checkout@0123456789abcdef0123456789abcdef01234567";
      const result = await check(file);
      assert.equal(result.exitCode, 1);
      assert.equal(result.stdout, "");
      assert.deepEqual(subjects(result.stderr, file), [
        `${file}:8: owner/project/.github/workflows/build.yml@main`,
        `${file}:17: ${pin}`,
        `${file}:18: ${pin}`
      ]);
    });
  await Promise.all([indexCases, remoteCases]);
});
