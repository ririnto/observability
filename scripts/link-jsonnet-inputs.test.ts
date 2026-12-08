/// <reference types="node" />

import assert from "node:assert/strict";
import {
  execFileSync,
  type ExecFileSyncOptionsWithStringEncoding
} from "node:child_process";
import {
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  readlinkSync,
  rmSync,
  writeFileSync
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const linker = fileURLToPath(
  new URL("./link-jsonnet-inputs.ts", import.meta.url)
);
const older = "1".repeat(40);
const newer = "2".repeat(40);

type Dependency = { remote: string; subdir?: string; version: string };

function fixture(t: { after: (clean: () => void) => void }) {
  const directory = mkdtempSync(join(tmpdir(), "link-jsonnet-inputs-"));
  t.after(() => rmSync(directory, { recursive: true, force: true }));
  const cache = join(directory, "cache");
  const bin = join(directory, "bin");
  const root = join(directory, "inputs");
  mkdirSync(bin);
  writeFileSync(
    join(bin, "go"),
    [
      "#!/bin/sh",
      'case "$4" in',
      "  github.com/example/unavailable@*)",
      '    echo "go: example: module unavailable" >&2',
      "    exit 1",
      "  ;;",
      "esac",
      `printf '{"Path": "%s", "Version": "v0.0.0", "Dir": "%s/%s"}\\n' "\${4%%@*}" "$CACHE" "$4"`,
      ""
    ].join("\n"),
    { mode: 0o755 }
  );
  const options: ExecFileSyncOptionsWithStringEncoding = {
    encoding: "utf-8",
    env: {
      ...process.env,
      CACHE: cache,
      PATH: `${bin}:${process.env.PATH ?? ""}`
    },
    stdio: ["ignore", "pipe", "pipe"]
  };
  return {
    root,
    module(repository: string, files: Record<string, string>): string {
      const path = join(cache, repository);
      for (const [file, content] of Object.entries(files)) {
        mkdirSync(join(path, file, ".."), { recursive: true });
        writeFileSync(join(path, file), content);
      }
      return path;
    },
    lockfile(name: string, dependencies: Dependency[]): string {
      const path = join(directory, name);
      writeFileSync(
        path,
        JSON.stringify({
          version: 1,
          dependencies: dependencies.map(
            ({ remote, subdir = "", version }) => ({
              source: { git: { remote, subdir } },
              version,
              sum: "unused"
            })
          )
        })
      );
      return path;
    },
    upstream(pins: Record<string, string>): string {
      const path = join(directory, "upstream.lock.json");
      writeFileSync(path, JSON.stringify(pins));
      return path;
    },
    run(...args: string[]): void {
      execFileSync(process.execPath, [linker, root, ...args], options);
    }
  };
}

test("links pinned sources and vendor packages from the Go module cache", (t) => {
  const f = fixture(t);
  const mixin = f.module(`github.com/sigs/mixin@${older}`, {
    "jsonnetfile.lock.json": JSON.stringify({ version: 1, dependencies: [] }),
    "mixin.libsonnet": "{}"
  });
  const grafonnet = f.module(`github.com/example/grafonnet@${older}`, {
    "gen/v11/main.libsonnet": "{}"
  });
  const helpers = f.module(`github.com/example/helpers@${older}`, {
    "helpers.libsonnet": "{}"
  });
  const upstream = f.upstream({
    "kubernetes-mixin": `github.com/sigs/mixin@${older}`
  });
  const istio = f.lockfile("istio.json", [
    {
      remote: "https://github.com/example/grafonnet.git",
      subdir: "gen/v11",
      version: older
    },
    { remote: "https://github.com/example/helpers.git", version: older }
  ]);

  f.run(
    upstream,
    `shared=${f.root}/upstream/kubernetes-mixin/jsonnetfile.lock.json`,
    `istio=${istio}`
  );

  assert.equal(
    readlinkSync(join(f.root, "upstream", "kubernetes-mixin")),
    mixin
  );
  assert.equal(
    readlinkSync(
      join(f.root, "vendor", "istio", "github.com/example/grafonnet/gen/v11")
    ),
    join(grafonnet, "gen/v11")
  );
  assert.equal(
    readlinkSync(join(f.root, "vendor", "istio", "github.com/example/helpers")),
    helpers
  );
  assert.deepEqual(readdirSync(join(f.root, "vendor")), ["istio", "shared"]);
  assert.equal(
    readFileSync(
      join(f.root, "upstream", "kubernetes-mixin", "mixin.libsonnet"),
      "utf-8"
    ),
    "{}"
  );
});

test("keeps each locked revision and replaces an earlier tree", (t) => {
  const f = fixture(t);
  const previous = f.module(`github.com/example/grafonnet@${older}`, {});
  const current = f.module(`github.com/example/grafonnet@${newer}`, {});
  const upstream = f.upstream({});
  const grafonnet = { remote: "https://github.com/example/grafonnet" };
  f.run(
    upstream,
    `mixins=${f.lockfile("both.json", [
      { ...grafonnet, subdir: "gen/v11", version: older },
      { ...grafonnet, subdir: "gen/v12", version: newer }
    ])}`
  );

  f.run(
    upstream,
    `mixins=${f.lockfile("one.json", [{ ...grafonnet, subdir: "gen/v12", version: newer }])}`
  );

  const tree = join(f.root, "vendor", "mixins", "github.com/example");
  assert.deepEqual(readdirSync(tree), ["grafonnet"]);
  assert.equal(
    readlinkSync(join(tree, "grafonnet", "gen/v12")),
    join(current, "gen/v12")
  );
  assert.notEqual(previous, current);
  assert.equal(readdirSync(f.root).length, 3);
});

test("refuses a directory that holds other files", (t) => {
  const f = fixture(t);
  mkdirSync(f.root, { recursive: true });
  writeFileSync(join(f.root, "keep"), "content");

  assert.throws(
    () => f.run(f.upstream({})),
    /Refusing to manage .* which holds files that this script did not create/
  );
  assert.equal(readFileSync(join(f.root, "keep"), "utf-8"), "content");
});

test("fails with the Go error when a pinned module is unavailable", (t) => {
  const f = fixture(t);
  const upstream = f.upstream({
    "missing-mixin": `github.com/example/unavailable@${older}`
  });

  assert.throws(
    () => f.run(upstream),
    (error: unknown) =>
      error instanceof Error &&
      "stderr" in error &&
      String(error.stderr).includes("go: example: module unavailable") &&
      error.message.includes("github.com/example/unavailable")
  );
});
