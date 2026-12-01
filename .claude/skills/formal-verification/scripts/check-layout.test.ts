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
const runChecker = async (cwd: string, ...args: string[]) => {
  const child = spawn(execPath, [checker, ...args], {
    cwd,
    env: fixtureEnv,
    stdio: ["ignore", "ignore", "pipe"]
  });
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
const cases = [
  {
    name: "misplaced-readme",
    path: `${skill}/references/README.md`,
    source: "# Model reference\n",
    status: 1,
    diagnostic: `${skill}/references/<model>/README.md`
  },
  {
    name: "misplaced-model-script",
    path: `${skill}/scripts/render-probe.ts`,
    source: 'export const source = "../references/foo-bar/statechart.mmd";\n',
    status: 1,
    diagnostic: `${skill}/scripts/foo-bar/render-probe.ts`
  },
  {
    name: "placed-model-script",
    path: `${skill}/scripts/foo-bar/render-probe.ts`,
    source:
      'export const source = "../../references/foo-bar/statechart.mmd";\n',
    status: 0
  },
  {
    name: "misplaced-skill-entry",
    path: `${skill}/references/foo-bar/SKILL.md`,
    source: "# Formal verification\n",
    status: 1,
    diagnostic: "a tracked regular file at the skill root",
    replaces: `${skill}/SKILL.md`
  },
  {
    name: "misplaced-skill-manifest",
    path: `${skill}/references/foo-bar/package.json`,
    source: '{"type":"module"}\n',
    status: 1,
    diagnostic: "a tracked regular file at the skill root",
    replaces: `${skill}/package.json`
  },
  {
    name: "wrong-agent-link",
    path: ".agents/skills",
    source: "",
    status: 1,
    diagnostic: "a symlink to .claude/skills",
    target: "../.claude"
  },
  {
    name: "normalized-model",
    path: "probe.ts",
    source: 'export const model = "foo-bar.tla";\n',
    status: 1
  },
  {
    name: "unmatched-model",
    path: "probe.ts",
    source: 'export const model = "other.tla";\n',
    status: 0
  },
  {
    name: "node-shebang",
    path: "probe",
    source: '#!/usr/bin/env node\nconsole.log("Foo_Bar.tla");\n',
    status: 1
  },
  {
    name: "pele-import",
    path: "probe.mjs",
    source: 'import { render } from "pele";\n',
    status: 1
  },
  {
    name: "pele-template-import",
    path: "probe.mjs",
    source: "await import(`pele`);\n",
    status: 1
  },
  {
    name: "unrelated-template-import",
    path: "probe.mjs",
    source: "await import(`node:fs`);\n",
    status: 0
  },
  {
    name: "tracked-script-link",
    path: "probe.sh",
    source: 'model="Foo_Bar.tla"\n',
    status: 1,
    target: "notes.txt"
  },
  {
    name: "tracked-ordinary-link",
    path: "probe.sh",
    source: "width=4\n",
    status: 0,
    target: "notes.txt"
  },
  {
    name: "tracked-parent-link",
    path: "probe.sh",
    source: 'model="Foo_Bar.tla"\n',
    status: 1,
    target: "docs/../notes.txt"
  },
  {
    name: "tracked-missing-component-link",
    path: "probe.sh",
    source: 'model="Foo_Bar.tla"\n',
    status: 0,
    target: "missing/../notes.txt"
  },
  {
    name: "tracked-directory-link",
    path: "probe.sh",
    source: 'model="Foo_Bar.tla"\n',
    status: 0,
    target: "docs"
  },
  {
    name: "tracked-metadata-link",
    path: "probe.sh",
    source: 'model="Foo_Bar.tla"\n',
    status: 0,
    target: ".git/../notes.txt"
  },
  {
    name: "tracked-outside-link",
    path: "probe.sh",
    source: 'model="Foo_Bar.tla"\n',
    status: 0,
    target: "../notes.txt"
  },
  {
    name: "tracked-dangling-link",
    path: "probe.sh",
    source: 'model="Foo_Bar.tla"\n',
    status: 0,
    target: "missing.txt"
  },
  {
    name: "tracked-nonregular-link",
    path: "probe.sh",
    source: 'model="Foo_Bar.tla"\n',
    status: 0,
    target: "alias.txt"
  },
  {
    name: "tracked-link-with-shebang",
    path: "probe",
    source: '#!/usr/bin/env bash\nmodel="Foo_Bar.tla"\n',
    status: 1,
    target: `${skill}/scripts/notes.ts`
  },
  {
    name: "ruby-script",
    path: "probe.rb",
    source: 'puts "Foo_Bar.tla"\n',
    status: 1
  },
  {
    name: "neutral-mjs",
    path: "neutral.mjs",
    source: 'export const label = "everyday";\n',
    status: 0
  },
  {
    name: "markdown-note",
    path: "note.md",
    source: "See `Foo_Bar.tla`.\n",
    status: 0
  },
  {
    name: "large-config",
    path: "settings.conf",
    source: `model = "Foo_Bar.tla"\n#!${"x".repeat(2 * 1024 * 1024)}\n`,
    status: 0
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

const testFixture = ({
  name,
  path: file,
  source,
  status: expectedStatus,
  diagnostic,
  replaces,
  target: linkTarget
}: (typeof selectedCases)[number]) => {
  void test(name, async (context) => {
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
    for (const [entry, content] of [
      ["SKILL.md", "# Formal verification\n"],
      ["package.json", '{"type":"module"}\n']
    ] as const) {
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
    const indexed = await runChecker(cwd);
    if (name === "tracked-script-link") {
      fixtureGit(cwd, "add", "--", notes);
      const neutralTree = fixtureGit(cwd, "write-tree").trim();
      fixtureGit(cwd, "read-tree", tree);
      const fromNeutralTree = await runChecker(cwd, neutralTree);
      context.diagnostic(
        `neutral tree with formal index: exit=${fromNeutralTree.status}`
      );
      assert.equal(fromNeutralTree.status, 0);
      assert.equal(fromNeutralTree.stderr, "");
    }
    fixtureGit(cwd, "read-tree", "--empty");
    const fromTree = await runChecker(cwd, tree);
    const scriptName = `${path.basename(file, path.extname(file))}.ts`;
    const expectedDiagnostic =
      expectedStatus === 0
        ? ""
        : `${replaces ?? file}: expected ${diagnostic ?? `${skill}/scripts/${scriptName} or ${skill}/scripts/<model>/${scriptName}`}\n`;
    context.diagnostic(
      `checker exit status: index=${indexed.status}, tree=${fromTree.status}`
    );
    for (const result of [indexed, fromTree]) {
      assert.equal(result.status, expectedStatus);
      assert.equal(result.stderr, expectedDiagnostic);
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
