import assert from "node:assert/strict";
import { execFileSync, spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync
} from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { argv, env, execPath } from "node:process";
import { text } from "node:stream/consumers";
import type { TestContext } from "node:test";
import { describe, test } from "node:test";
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
interface Fixture {
  readonly name: string;
  readonly path: string;
  readonly source: string;
  readonly status: 0 | 1;
  readonly diagnostic?: string;
  readonly replaces?: string;
  readonly target?: string;
}

type FileCase = readonly [
  name: string,
  path: string,
  source: string,
  status: 0 | 1,
  diagnostic?: string,
  replaces?: string
];

const modelSource = 'model="Foo_Bar.tla"\n';
const chartSource =
  'export const source = "../references/foo-bar/statechart.mmd";\n';
const rootControls = [
  ["entry", "SKILL.md", "# Formal verification\n"],
  ["manifest", "package.json", '{"type":"module"}\n']
] as const;
const files: readonly FileCase[] = [
  [
    "misplaced-readme",
    `${skill}/references/README.md`,
    "# Model reference\n",
    1,
    `${skill}/references/<model>/README.md`
  ],
  [
    "misplaced-model-script",
    `${skill}/scripts/render-probe.ts`,
    chartSource,
    1,
    `${skill}/scripts/foo-bar/render-probe.ts`
  ],
  [
    "placed-model-script",
    `${skill}/scripts/foo-bar/render-probe.ts`,
    chartSource.replace("../", "../../"),
    0
  ],
  ...rootControls.map(([name, file, source]): FileCase => [
    `misplaced-skill-${name}`,
    `${skill}/references/foo-bar/${file}`,
    source,
    1,
    "a tracked regular file at the skill root",
    `${skill}/${file}`
  ]),
  ["normalized-model", "probe.ts", 'export const model = "foo-bar.tla";\n', 1],
  ["unmatched-model", "probe.ts", 'export const model = "other.tla";\n', 0],
  [
    "node-shebang",
    "probe",
    '#!/usr/bin/env node\nconsole.log("Foo_Bar.tla");\n',
    1
  ],
  ["pele-import", "probe.mjs", 'import { render } from "pele";\n', 1],
  ["pele-template-import", "probe.mjs", "await import(`pele`);\n", 1],
  ["unrelated-template-import", "probe.mjs", "await import(`node:fs`);\n", 0],
  ["ruby-script", "probe.rb", 'puts "Foo_Bar.tla"\n', 1],
  ["neutral-mjs", "neutral.mjs", 'export const label = "everyday";\n', 0],
  ["markdown-note", "note.md", "See `Foo_Bar.tla`.\n", 0],
  [
    "large-config",
    "settings.conf",
    `model = "Foo_Bar.tla"\n#!${"x".repeat(2 * 1024 * 1024)}\n`,
    0
  ]
];
const cases: readonly Fixture[] = [
  ...files.map(([name, file, source, status, diagnostic, replaces]) => ({
    name,
    path: file,
    source,
    status,
    diagnostic,
    replaces
  })),
  {
    name: "wrong-agent-link",
    path: ".agents/skills",
    source: "",
    status: 1,
    diagnostic: "a symlink to .claude/skills",
    target: "../.claude"
  },
  ...(
    [
      ["script", "notes.txt", 1],
      ["ordinary", "notes.txt", 0],
      ["parent", "docs/../notes.txt", 1],
      ["missing-component", "missing/../notes.txt", 0],
      ["directory", "docs", 0],
      ["metadata", ".git/../notes.txt", 0],
      ["outside", "../notes.txt", 0],
      ["dangling", "missing.txt", 0],
      ["nonregular", "alias.txt", 0]
    ] satisfies [string, string, 0 | 1][]
  ).map(([name, target, status]) => ({
    name: `tracked-${name}-link`,
    path: "probe.sh",
    source: name === "ordinary" ? "width=4\n" : modelSource,
    status,
    target
  })),
  {
    name: "tracked-link-with-shebang",
    path: "probe",
    source: '#!/usr/bin/env bash\nmodel="Foo_Bar.tla"\n',
    status: 1,
    target: `${skill}/scripts/notes.ts`
  }
];

const selectedCases =
  selectedCase === undefined
    ? cases
    : cases.filter(({ name }) => name === selectedCase);
const environmentCase = "isolated-git-environment";
assert.ok(
  selectedCases.length > 0 || selectedCase === environmentCase,
  `Unknown fixture: ${selectedCase}`
);

const installFixture = (
  context: TestContext,
  { name, path: file, source, replaces, target: linkTarget }: Fixture
) => {
  const cwd = mkdtempSync(path.join(tmpdir(), "observability-layout-"));
  context.after(() => {
    rmSync(cwd, { force: true, recursive: true });
  });
  const modelDirectory = `${skill}/assets/foo-bar`;
  fixtureGit(cwd, "init", "--quiet");
  mkdirSync(path.join(cwd, modelDirectory), { recursive: true });
  mkdirSync(path.join(cwd, skill, "scripts"), { recursive: true });
  symlinkSync(
    fileURLToPath(new URL("../node_modules", import.meta.url)),
    path.join(cwd, skill, "node_modules"),
    "junction"
  );
  writeFileSync(path.join(cwd, checker), checkerSource);
  writeFileSync(
    path.join(cwd, modelDirectory, "Foo_Bar.tla"),
    "---- MODULE Foo_Bar ----\n====\n"
  );
  mkdirSync(path.join(cwd, path.dirname(file)), { recursive: true });
  mkdirSync(path.join(cwd, ".agents"), { recursive: true });
  const tracked = [modelDirectory, file];
  for (const [, entry, content] of rootControls) {
    const rootFile = `${skill}/${entry}`;
    if (rootFile !== replaces) {
      writeFileSync(path.join(cwd, rootFile), content);
      tracked.push(rootFile);
    }
  }
  if (file !== ".agents/skills") {
    symlinkSync("../.claude/skills", path.join(cwd, ".agents/skills"));
    tracked.push(".agents/skills");
  }
  const notes =
    name === "tracked-link-with-shebang"
      ? `${skill}/scripts/notes.ts`
      : "notes.txt";
  if (linkTarget === undefined) {
    writeFileSync(path.join(cwd, file), source);
  } else {
    mkdirSync(path.join(cwd, "docs"));
    writeFileSync(path.join(cwd, ".git/notes.txt"), source);
    writeFileSync(path.join(cwd, "docs/example.txt"), "Tracked directory.");
    writeFileSync(path.join(cwd, notes), source);
    if (linkTarget === "alias.txt") {
      symlinkSync(notes, path.join(cwd, "alias.txt"));
      tracked.push("alias.txt");
    }
    symlinkSync(linkTarget, path.join(cwd, file));
    tracked.push("docs", notes);
  }
  fixtureGit(cwd, "add", "--", ...tracked);
  if (linkTarget !== undefined) {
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
  void test(fixture.name, async (context) => {
    const { cwd, tree, neutralTree } = installFixture(context, fixture);
    const { path: file, status, diagnostic, replaces } = fixture;
    const scriptName = `${path.basename(file, path.extname(file))}.ts`;
    const expectedDiagnostic =
      status === 0
        ? ""
        : `${replaces ?? file}: expected ${diagnostic ?? `${skill}/scripts/${scriptName} or ${skill}/scripts/<model>/${scriptName}`}\n`;
    const [indexed, fromTree, fromNeutralTree] = await Promise.allSettled([
      runChecker(cwd),
      runChecker(cwd, tree, path.join(cwd, ".git/empty-index")),
      neutralTree === undefined ? undefined : runChecker(cwd, neutralTree)
    ]);
    if (
      fromNeutralTree?.status === "fulfilled" &&
      fromNeutralTree.value !== undefined
    ) {
      context.diagnostic(
        `neutral tree with formal index: exit=${fromNeutralTree.value.status}`
      );
      assert.deepEqual(fromNeutralTree.value, { status: 0, stderr: "" });
    } else if (fromNeutralTree?.status === "rejected") {
      throw fromNeutralTree.reason;
    }
    if (indexed.status === "rejected") {
      throw indexed.reason;
    }
    if (fromTree.status === "rejected") {
      throw fromTree.reason;
    }
    context.diagnostic(
      `checker exit status: index=${indexed.value.status}, tree=${fromTree.value.status}`
    );
    for (const result of [indexed.value, fromTree.value]) {
      assert.deepEqual(result, { status, stderr: expectedDiagnostic });
    }
  });
};

if (selectedCases.length > 0) {
  void describe("formal verification layout", { concurrency: 2 }, () => {
    for (const fixture of selectedCases) {
      testFixture(fixture);
    }
  });
}

if (selectedCase === undefined || selectedCase === environmentCase) {
  await test(environmentCase, (context) => {
    const cwd = mkdtempSync(path.join(tmpdir(), "observability-git-sentinel-"));
    context.after(() => {
      rmSync(cwd, { force: true, recursive: true });
    });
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
    const indexBefore = readFileSync(index);
    const configBefore = readFileSync(config);
    const bareBefore = fixtureGit(
      cwd,
      "config",
      "--local",
      "--get",
      "core.bare"
    ).trim();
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
    const bareAfter = fixtureGit(
      cwd,
      "config",
      "--local",
      "--get",
      "core.bare"
    ).trim();
    context.diagnostic(`sentinel core.bare: ${bareBefore} -> ${bareAfter}`);
    assert.equal(bareBefore, "false");
    assert.equal(bareAfter, "false");
    assert.deepEqual(readFileSync(config), configBefore);
    assert.deepEqual(readFileSync(index), indexBefore);
    assert.ifError(result.error);
    assert.equal(result.status, 0, result.stdout + result.stderr);
  });
}
