import assert from "node:assert/strict";
import { execFileSync, spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import {
  cpSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  unlinkSync,
  symlinkSync,
  writeFileSync
} from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { argv, env, execPath } from "node:process";
import { text } from "node:stream/consumers";
import { after, describe, test } from "node:test";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";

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
const gitVariables = new Set(
  execFileSync("git", ["rev-parse", "--local-env-vars"], {
    encoding: "utf-8"
  })
    .trim()
    .split("\n")
);
const fixtureEnv = Object.fromEntries(
  Object.entries(env).filter(([variable]) => !gitVariables.has(variable))
);
const fixtureOptions = (cwd: string | URL) => ({
  cwd,
  encoding: "utf-8" as const,
  env: fixtureEnv
});
const fixtureGit = (cwd: string | URL, ...args: string[]): string =>
  execFileSync("git", args, fixtureOptions(cwd));
const runChecker = async (cwd: string, tree?: string, index?: string) => {
  const child = spawn(
    execPath,
    tree === undefined ? [checker] : [checker, tree],
    {
      cwd,
      env:
        index === undefined
          ? fixtureEnv
          : { ...fixtureEnv, GIT_INDEX_FILE: index },
      stdio: ["ignore", "ignore", "pipe"]
    }
  );
  const [outcome, stderr]: [unknown[], string] = await Promise.all([
    once(child, "close"),
    text(child.stderr)
  ]);
  const [status] = outcome;
  if (typeof status !== "number") {
    throw new TypeError("Layout checker did not exit normally.");
  }
  return { status, stderr };
};
const checkerSource =
  checkerRef === undefined
    ? readFileSync(new URL("check-layout.ts", import.meta.url), "utf-8")
    : fixtureGit(
        new URL("../../../../", import.meta.url),
        "show",
        `${checkerRef}:${checker}`
      );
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

const scratch = mkdtempSync(path.join(tmpdir(), "observability-layout-"));
after(() => {
  rmSync(scratch, { force: true, recursive: true });
});
const seed = path.join(scratch, "seed");
const writeFixtureFile = (cwd: string, file: string, contents: string) => {
  mkdirSync(path.join(cwd, path.dirname(file)), { recursive: true });
  writeFileSync(path.join(cwd, file), contents);
};
const installSeed = () => {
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
  fixtureGit(seed, "init", "--quiet", "--template=");
  fixtureGit(seed, "add", "--", agentLink, ...Object.keys(tracked));
};

const installFixture = ([name, file, input, , remove]: Fixture) => {
  const cwd = path.join(scratch, name);
  cpSync(seed, cwd, { recursive: true, verbatimSymlinks: true });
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
  fixtureGit(cwd, "add", "--", ...staged);
  if (typeof input !== "string") {
    writeFileSync(path.join(cwd, notes), "Different checkout bytes.");
  }
  const tree = fixtureGit(cwd, "write-tree").trim();
  if (name !== "tracked-script-link") {
    return { cwd, tree };
  }
  fixtureGit(cwd, "add", "--", notes);
  const neutralTree = fixtureGit(cwd, "write-tree").trim();
  fixtureGit(cwd, "read-tree", tree);
  return { cwd, tree, neutralTree };
};

const testFixture = (fixture: Fixture) => {
  const [name, file, , expected, remove] = fixture;
  void test(name, async (context) => {
    const { cwd, tree, neutralTree } = installFixture(fixture);
    const script = `${path.basename(file, path.extname(file))}.ts`;
    const result = {
      status: expected === undefined ? 0 : 1,
      stderr:
        expected === undefined
          ? ""
          : `${remove ?? file}: expected ${expected === true ? `${skill}/scripts/${script} or ${skill}/scripts/<model>/${script}` : expected}\n`
    };
    const outcomes = await Promise.allSettled([
      runChecker(cwd),
      runChecker(cwd, tree, path.join(cwd, ".git/empty-index")),
      ...(neutralTree === undefined ? [] : [runChecker(cwd, neutralTree)])
    ]);
    const [indexed, fromTree, fromNeutralTree] = outcomes.map((outcome) => {
      if (outcome.status === "rejected") {
        throw outcome.reason;
      }
      return outcome.value;
    });
    if (fromNeutralTree !== undefined) {
      context.diagnostic(
        `neutral tree with formal index: exit=${fromNeutralTree.status}`
      );
      assert.deepEqual(fromNeutralTree, { status: 0, stderr: "" });
    }
    context.diagnostic(
      `checker exit status: index=${indexed?.status}, tree=${fromTree?.status}`
    );
    assert.deepEqual(indexed, result);
    assert.deepEqual(fromTree, result);
  });
};

const testCompatibility = (name: (typeof compatibilityCases)[number]) => {
  void test(name, async () => {
    const cwd = path.join(scratch, name);
    cpSync(seed, cwd, { recursive: true, verbatimSymlinks: true });
    if (name === "chart-gitlink" || name === "chart-replacement-object") {
      const seedTree = fixtureGit(cwd, "write-tree").trim();
      writeFileSync(
        path.join(cwd, ".git/fixture-message"),
        name === "chart-gitlink"
          ? "Record local gitlink fixture"
          : "x".repeat(256 * 1024)
      );
      const commit = fixtureGit(
        cwd,
        "-c",
        "user.name=Fixture",
        "-c",
        "user.email=fixture@example.invalid",
        "commit-tree",
        seedTree,
        "-F",
        ".git/fixture-message"
      ).trim();
      if (name === "chart-gitlink") {
        fixtureGit(
          cwd,
          "update-index",
          "--add",
          "--cacheinfo",
          `160000,${commit},chart.mmd`
        );
      } else {
        writeFixtureFile(cwd, "chart.mmd", "A replaceable chart.\n");
        writeFixtureFile(cwd, "next.mmd", "A regular chart.\n");
        fixtureGit(cwd, "add", "--", "chart.mmd", "next.mmd");
        const blob = fixtureGit(cwd, "rev-parse", ":chart.mmd").trim();
        fixtureGit(cwd, "update-ref", `refs/replace/${blob}`, commit);
      }
      const tree = fixtureGit(cwd, "write-tree").trim();
      const outcomes = await Promise.allSettled([
        runChecker(cwd),
        runChecker(cwd, tree, path.join(cwd, ".git/empty-index"))
      ]);
      assert.deepEqual(outcomes, [
        { status: "fulfilled", value: { status: 0, stderr: "" } },
        { status: "fulfilled", value: { status: 0, stderr: "" } }
      ]);
    } else if (name === "oversized-blob") {
      const file = "oversized.ts";
      const contents = "x".repeat(1024 * 1024);
      writeFixtureFile(cwd, file, contents);
      fixtureGit(cwd, "add", "--", file);
      assert.deepEqual(await runChecker(cwd), { status: 0, stderr: "" });
      writeFixtureFile(cwd, file, `${contents}x`);
      fixtureGit(cwd, "add", "--", file);
      const result = await runChecker(cwd);
      assert.equal(result.status, 1);
      const failure =
        /^(?:<ref \*\d+> )?Error: spawnSync git (?<code>\w+)$/mu.exec(
          result.stderr
        );
      const invocation =
        /^\s*spawnargs: \[ 'show', ':(?<file>[^']+)' \]/mu.exec(result.stderr);
      assert.equal(failure?.groups?.code, "ENOBUFS");
      assert.equal(invocation?.groups?.file, file);
    } else {
      const file = "conflicted.ts";
      const blob = fixtureGit(cwd, "rev-parse", ":docs/example.txt").trim();
      fixtureGit(
        cwd,
        "update-index",
        "--add",
        "--cacheinfo",
        `100644,${blob},${file}`
      );
      assert.deepEqual(await runChecker(cwd), { status: 0, stderr: "" });
      execFileSync("git", ["update-index", "--index-info"], {
        ...fixtureOptions(cwd),
        input: `0 ${"0".repeat(blob.length)}\t${file}\n100644 ${blob} 1\t${file}\n`
      });
      const result = await runChecker(cwd);
      assert.equal(result.status, 1);
      const diagnostic =
        /^fatal: path '(?<file>[^']+)' is in the index, but not at stage 0$/mu.exec(
          result.stderr
        );
      assert.equal(diagnostic?.groups?.file, file);
    }
  });
};

if (selectedCases.length > 0 || selectedCompatibilityCases.length > 0) {
  installSeed();
  void describe("formal verification layout", { concurrency: 2 }, () => {
    for (const fixture of selectedCases) {
      testFixture(fixture);
    }
    for (const name of selectedCompatibilityCases) {
      testCompatibility(name);
    }
  });
}

if (selectedCase === undefined || selectedCase === environmentCase) {
  await test(environmentCase, (context) => {
    const cwd = path.join(scratch, "sentinel");
    mkdirSync(cwd);
    fixtureGit(cwd, "init", "--quiet");
    writeFileSync(path.join(cwd, "sentinel.txt"), "Keep this staged.\n");
    fixtureGit(cwd, "add", "--", "sentinel.txt");
    const tree = fixtureGit(cwd, "write-tree").trim();
    const commit = fixtureGit(
      cwd,
      "-c",
      "user.name=Fixture",
      "-c",
      "user.email=fixture@example.invalid",
      "commit-tree",
      tree,
      "-m",
      "Record sentinel fixture"
    ).trim();
    fixtureGit(cwd, "update-ref", "HEAD", commit);
    const gitDir = path.join(cwd, ".git");
    const alternateObjects = path.join(gitDir, "alternate-objects");
    mkdirSync(alternateObjects);
    const index = path.join(gitDir, "index");
    const config = path.join(gitDir, "config");
    const snapshot = () => ({
      index: readFileSync(index),
      config: readFileSync(config),
      bare: fixtureGit(cwd, "config", "--local", "--get", "core.bare").trim()
    });
    const before = snapshot();
    const result = spawnSync(
      execPath,
      [import.meta.filename, "--checker-ref=HEAD", "node-shebang"],
      {
        ...fixtureOptions(cwd),
        env: {
          ...fixtureEnv,
          GIT_DIR: gitDir,
          GIT_WORK_TREE: cwd,
          GIT_INDEX_FILE: index,
          GIT_OBJECT_DIRECTORY: path.join(gitDir, "objects"),
          GIT_ALTERNATE_OBJECT_DIRECTORIES: alternateObjects,
          GIT_COMMON_DIR: gitDir
        }
      }
    );
    const current = snapshot();
    context.diagnostic(`sentinel core.bare: ${before.bare} -> ${current.bare}`);
    assert.equal(before.bare, "false");
    assert.deepEqual(current, before);
    assert.ifError(result.error);
    assert.equal(result.status, 0, result.stdout + result.stderr);
  });
}
