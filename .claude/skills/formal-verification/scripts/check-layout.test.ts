import assert from "node:assert/strict";
import {
  mkdirSync,
  mkdtempDisposableSync,
  readFileSync,
  unlinkSync,
  symlinkSync,
  writeFileSync
} from "node:fs";
import { cp } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import { argv, env, execPath } from "node:process";
import { describe, test } from "node:test";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";

import { execa } from "execa";

const skill = ".claude/skills/formal-verification";
const checker = `${skill}/scripts/check-layout.ts`;
const {
  positionals: [selectedCase],
  values: { "checker-ref": checkerRef }
} = parseArgs({
  args: argv.slice(2),
  allowPositionals: true,
  options: { "checker-ref": { type: "string" } }
});
const { stdout: variables } = await execa(
  "git",
  ["rev-parse", "--local-env-vars"],
  { timeout: 30_000 }
);
const gitVariables = new Set(variables.split("\n"));
const fixtureEnv = Object.fromEntries(
  Object.entries(env).filter(([variable]) => !gitVariables.has(variable))
);
const run = execa({
  timeout: 30_000,
  stripFinalNewline: false,
  extendEnv: false,
  env: fixtureEnv
});
const fixtureGit = async (cwd: string | URL, ...args: string[]) => {
  const { stdout } = await run("git", args, { cwd, stripFinalNewline: true });
  return stdout;
};
const runChecker = async (cwd: string, tree?: string, index?: string) =>
  await run(execPath, tree === undefined ? [checker] : [checker, tree], {
    cwd,
    env: index === undefined ? {} : { GIT_INDEX_FILE: index }
  });
let checkerSource: string;
if (checkerRef === undefined) {
  checkerSource = readFileSync(
    new URL("check-layout.ts", import.meta.url),
    "utf-8"
  );
} else {
  const { stdout } = await run("git", ["show", `${checkerRef}:${checker}`], {
    cwd: new URL("../../../../", import.meta.url)
  });
  checkerSource = stdout;
}
interface Link {
  readonly target: string;
  readonly contents: string;
}
type Fixture = readonly [
  name: string,
  file: string,
  input: string | Link,
  expected?: true | string,
  remove?: string
];

const agentLink = ".agents/skills";
const model = `${skill}/assets/foo-bar/Foo_Bar.tla`;
const rootFiles = {
  [`${skill}/SKILL.md`]: "# Formal verification\n",
  [`${skill}/package.json`]: '{"type":"module"}\n'
};
const chartSource =
  'export const source = "../references/foo-bar/statechart.mmd";\n';
const modelSource = 'model="Foo_Bar.tla"\n';
const cases: readonly Fixture[] = [
  [
    "misplaced-readme",
    `${skill}/references/README.md`,
    "# Model reference\n",
    `${skill}/references/<model>/README.md`
  ],
  [
    "misplaced-model-script",
    `${skill}/scripts/render-probe.ts`,
    chartSource,
    `${skill}/scripts/foo-bar/render-probe.ts`
  ],
  [
    "placed-model-script",
    `${skill}/scripts/foo-bar/render-probe.ts`,
    chartSource.replace("../", "../../")
  ],
  ...Object.entries(rootFiles).map(([file, contents]): Fixture => [
    file.endsWith("SKILL.md")
      ? "misplaced-skill-entry"
      : "misplaced-skill-manifest",
    `${skill}/references/foo-bar/${path.basename(file)}`,
    contents,
    "a tracked regular file at the skill root",
    file
  ]),
  [
    "normalized-model",
    "probe.ts",
    'export const model = "foo-bar.tla";\n',
    true
  ],
  ["unmatched-model", "probe.ts", 'export const model = "other.tla";\n'],
  [
    "node-shebang",
    "probe",
    '#!/usr/bin/env node\nconsole.log("Foo_Bar.tla");\n',
    true
  ],
  ["pele-import", "probe.mjs", 'import { render } from "pele";\n', true],
  ["pele-template-import", "probe.mjs", "await import(`pele`);\n", true],
  ["unrelated-template-import", "probe.mjs", "await import(`node:fs`);\n"],
  ["ruby-script", "probe.rb", 'puts "Foo_Bar.tla"\n', true],
  ["neutral-mjs", "neutral.mjs", 'export const label = "everyday";\n'],
  ["markdown-note", "note.md", "See `Foo_Bar.tla`.\n"],
  [
    "large-config",
    "settings.conf",
    `model = "Foo_Bar.tla"\n#!${"x".repeat(2 * 1024 * 1024)}\n`
  ],
  [
    "wrong-agent-link",
    agentLink,
    { target: "../.claude", contents: "" },
    "a symlink to .claude/skills",
    agentLink
  ],
  ...Object.entries({
    script: "notes.txt",
    ordinary: "notes.txt",
    parent: "docs/../notes.txt",
    "missing-component": "missing/../notes.txt",
    directory: "docs",
    metadata: ".git/../notes.txt",
    outside: "../notes.txt",
    dangling: "missing.txt",
    nonregular: "alias.txt"
  }).map(([name, target]): Fixture => [
    `tracked-${name}-link`,
    "probe.sh",
    { target, contents: name === "ordinary" ? "width=4\n" : modelSource },
    name === "script" || name === "parent" ? true : undefined
  ]),
  [
    "tracked-link-with-shebang",
    "probe",
    {
      target: `${skill}/scripts/notes.ts`,
      contents: `#!/usr/bin/env bash\n${modelSource}`
    },
    true
  ]
];

const selectedCases =
  selectedCase === undefined
    ? cases
    : cases.filter(([name]) => name === selectedCase);
const environmentCase = "isolated-git-environment";
const compatibilityCases = [
  "chart-gitlink",
  "chart-replacement-object",
  "oversized-blob",
  "unmerged-blob"
] as const;
const selectedCompatibilityCases = compatibilityCases.filter(
  (name) => selectedCase === undefined || name === selectedCase
);
assert.ok(
  selectedCases.length > 0 ||
    selectedCompatibilityCases.length > 0 ||
    selectedCase === environmentCase,
  `Unknown fixture: ${selectedCase}`
);

using directory = mkdtempDisposableSync(
  path.join(tmpdir(), "observability-layout-")
);
const scratch = directory.path;
const seed = path.join(scratch, "seed");
const writeFixtureFile = (cwd: string, file: string, contents: string) => {
  mkdirSync(path.join(cwd, path.dirname(file)), { recursive: true });
  writeFileSync(path.join(cwd, file), contents);
};
const installSeed = async () => {
  const tracked = {
    ...rootFiles,
    [model]: "---- MODULE Foo_Bar ----\n====\n",
    "docs/example.txt": "Tracked directory."
  };
  for (const [file, contents] of Object.entries(tracked)) {
    writeFixtureFile(seed, file, contents);
  }
  writeFixtureFile(seed, checker, checkerSource);
  mkdirSync(path.join(seed, ".agents"));
  symlinkSync("../.claude/skills", path.join(seed, agentLink));
  symlinkSync(
    fileURLToPath(new URL("../node_modules", import.meta.url)),
    path.join(seed, skill, "node_modules"),
    "junction"
  );
  await fixtureGit(seed, "init", "--quiet", "--template=");
  await fixtureGit(seed, "add", "--", agentLink, ...Object.keys(tracked));
};

const installFixture = async ([name, file, input, , remove]: Fixture) => {
  const cwd = path.join(scratch, name);
  await cp(seed, cwd, { recursive: true, verbatimSymlinks: true });
  const staged = new Set([file]);
  if (remove !== undefined) {
    unlinkSync(path.join(cwd, remove));
    staged.add(remove);
  }
  const notes =
    name === "tracked-link-with-shebang"
      ? `${skill}/scripts/notes.ts`
      : "notes.txt";
  if (typeof input === "string") {
    writeFixtureFile(cwd, file, input);
  } else {
    writeFileSync(path.join(cwd, ".git/notes.txt"), input.contents);
    writeFixtureFile(cwd, notes, input.contents);
    if (input.target === "alias.txt") {
      symlinkSync(notes, path.join(cwd, input.target));
      staged.add(input.target);
    }
    symlinkSync(input.target, path.join(cwd, file));
    staged.add(notes);
  }
  await fixtureGit(cwd, "add", "--", ...staged);
  if (typeof input !== "string") {
    writeFileSync(path.join(cwd, notes), "Different checkout bytes.");
  }
  return cwd;
};

const testFixture = (fixture: Fixture) => {
  const [name, file, , expected, remove] = fixture;
  void test(name, async () => {
    const cwd = await installFixture(fixture);
    const script = `${path.basename(file, path.extname(file))}.ts`;
    if (expected === undefined) {
      const { stderr } = await runChecker(cwd);
      assert.equal(stderr, "");
      return;
    }
    const error = {
      exitCode: 1,
      stderr: `${remove ?? file}: expected ${expected === true ? `${skill}/scripts/${script} or ${skill}/scripts/<model>/${script}` : expected}\n`
    };
    await assert.rejects(runChecker(cwd), error);
    if (name === "tracked-script-link") {
      const tree = await fixtureGit(cwd, "write-tree");
      await fixtureGit(cwd, "add", "--", "notes.txt");
      const neutralTree = await fixtureGit(cwd, "write-tree");
      await fixtureGit(cwd, "read-tree", tree);
      await assert.rejects(
        runChecker(cwd, tree, path.join(cwd, ".git/empty-index")),
        error
      );
      const { stderr } = await runChecker(cwd, neutralTree);
      assert.equal(stderr, "");
    }
  });
};

const testCompatibility = (name: (typeof compatibilityCases)[number]) => {
  void test(name, async () => {
    const cwd = path.join(scratch, name);
    await cp(seed, cwd, { recursive: true, verbatimSymlinks: true });
    if (name === "chart-gitlink" || name === "chart-replacement-object") {
      const seedTree = await fixtureGit(cwd, "write-tree");
      writeFileSync(
        path.join(cwd, ".git/fixture-message"),
        name === "chart-gitlink"
          ? "Record local gitlink fixture"
          : "x".repeat(256 * 1024)
      );
      const commit = await fixtureGit(
        cwd,
        "-c",
        "user.name=Fixture",
        "-c",
        "user.email=fixture@example.invalid",
        "commit-tree",
        seedTree,
        "-F",
        ".git/fixture-message"
      );
      if (name === "chart-gitlink") {
        await fixtureGit(
          cwd,
          "update-index",
          "--add",
          "--cacheinfo",
          `160000,${commit},chart.mmd`
        );
      } else {
        writeFixtureFile(cwd, "chart.mmd", "A replaceable chart.\n");
        writeFixtureFile(cwd, "next.mmd", "A regular chart.\n");
        await fixtureGit(cwd, "add", "--", "chart.mmd", "next.mmd");
        const blob = await fixtureGit(cwd, "rev-parse", ":chart.mmd");
        await fixtureGit(cwd, "update-ref", `refs/replace/${blob}`, commit);
      }
      const tree = await fixtureGit(cwd, "write-tree");
      const outcomes = await Promise.allSettled([
        runChecker(cwd),
        runChecker(cwd, tree, path.join(cwd, ".git/empty-index"))
      ]);
      for (const outcome of outcomes) {
        assert.equal(outcome.status, "fulfilled");
        assert.equal(outcome.value.stderr, "");
      }
    } else if (name === "oversized-blob") {
      const file = "oversized.ts";
      const contents = "x".repeat(1024 * 1024);
      writeFixtureFile(cwd, file, contents);
      await fixtureGit(cwd, "add", "--", file);
      const { stderr } = await runChecker(cwd);
      assert.equal(stderr, "");
      writeFixtureFile(cwd, file, `${contents}x`);
      await fixtureGit(cwd, "add", "--", file);
      await assert.rejects(runChecker(cwd), { exitCode: 1 });
    } else {
      const file = "conflicted.ts";
      const blob = await fixtureGit(cwd, "rev-parse", ":docs/example.txt");
      await fixtureGit(
        cwd,
        "update-index",
        "--add",
        "--cacheinfo",
        `100644,${blob},${file}`
      );
      const { stderr } = await runChecker(cwd);
      assert.equal(stderr, "");
      await run("git", ["update-index", "--index-info"], {
        cwd,
        input: `0 ${"0".repeat(blob.length)}\t${file}\n100644 ${blob} 1\t${file}\n`
      });
      await assert.rejects(runChecker(cwd), { exitCode: 1 });
    }
  });
};

if (selectedCases.length > 0 || selectedCompatibilityCases.length > 0) {
  await installSeed();
  await describe("formal verification layout", { concurrency: 2 }, () => {
    for (const fixture of selectedCases) {
      testFixture(fixture);
    }
    for (const name of selectedCompatibilityCases) {
      testCompatibility(name);
    }
  });
}

if (selectedCase === undefined || selectedCase === environmentCase) {
  await test(environmentCase, async (context) => {
    const cwd = path.join(scratch, "sentinel");
    mkdirSync(cwd);
    await fixtureGit(cwd, "init", "--quiet");
    writeFileSync(path.join(cwd, "sentinel.txt"), "Keep this staged.\n");
    await fixtureGit(cwd, "add", "--", "sentinel.txt");
    const tree = await fixtureGit(cwd, "write-tree");
    const commit = await fixtureGit(
      cwd,
      "-c",
      "user.name=Fixture",
      "-c",
      "user.email=fixture@example.invalid",
      "commit-tree",
      tree,
      "-m",
      "Record sentinel fixture"
    );
    await fixtureGit(cwd, "update-ref", "HEAD", commit);
    const gitDir = path.join(cwd, ".git");
    const alternateObjects = path.join(gitDir, "alternate-objects");
    mkdirSync(alternateObjects);
    const index = path.join(gitDir, "index");
    const config = path.join(gitDir, "config");
    const snapshot = async () => ({
      index: readFileSync(index),
      config: readFileSync(config),
      bare: await fixtureGit(cwd, "config", "--local", "--get", "core.bare")
    });
    const before = await snapshot();
    await run(
      execPath,
      [import.meta.filename, "--checker-ref=HEAD", "node-shebang"],
      {
        cwd,
        env: {
          GIT_DIR: gitDir,
          GIT_WORK_TREE: cwd,
          GIT_INDEX_FILE: index,
          GIT_OBJECT_DIRECTORY: path.join(gitDir, "objects"),
          GIT_ALTERNATE_OBJECT_DIRECTORIES: alternateObjects,
          GIT_COMMON_DIR: gitDir
        }
      }
    );
    const current = await snapshot();
    context.diagnostic(`sentinel core.bare: ${before.bare} -> ${current.bare}`);
    assert.equal(before.bare, "false");
    assert.deepEqual(current, before);
  });
}
