/// <reference types="node" />

import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import type { SpawnSyncOptionsWithStringEncoding } from "node:child_process";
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
import path from "node:path";
import { test } from "node:test";
import type { TestContext } from "node:test";
import { fileURLToPath } from "node:url";

const linker = fileURLToPath(
  new URL("link-jsonnet-inputs.ts", import.meta.url)
);
const older = "1".repeat(40);
const newer = "2".repeat(40);

interface Dependency {
  remote: string;
  subdir?: string;
  version: string;
}

interface Fixture {
  root: string;
  fail: (...args: string[]) => string;
  lockfile: (name: string, dependencies: Dependency[]) => string;
  module: (repository: string, files: Record<string, string>) => string;
  succeed: (...args: string[]) => void;
  upstream: (pins: Record<string, string>) => string;
}

const fixture = (t: TestContext): Fixture => {
  const directory = mkdtempSync(path.join(tmpdir(), "link-jsonnet-inputs-"));
  t.after(() => {
    rmSync(directory, { recursive: true, force: true });
  });
  const cache = path.join(directory, "cache");
  const bin = path.join(directory, "bin");
  const root = path.join(directory, "inputs");
  mkdirSync(bin);
  writeFileSync(
    path.join(bin, "go"),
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
  const options: SpawnSyncOptionsWithStringEncoding = {
    encoding: "utf-8",
    env: {
      ...process.env,
      CACHE: cache,
      PATH: `${bin}${path.delimiter}${process.env.PATH ?? ""}`
    }
  };
  const run = (...args: string[]) =>
    spawnSync(process.execPath, [linker, root, ...args], options);
  return {
    root,
    fail: (...args) => {
      const result = run(...args);
      assert.notEqual(result.status, 0);
      return result.stderr;
    },
    lockfile: (name, dependencies) => {
      const file = path.join(directory, name);
      writeFileSync(
        file,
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
      return file;
    },
    module: (repository, files) => {
      const home = path.join(cache, repository);
      for (const [file, contents] of Object.entries(files)) {
        mkdirSync(path.join(home, file, ".."), { recursive: true });
        writeFileSync(path.join(home, file), contents);
      }
      return home;
    },
    succeed: (...args) => {
      const result = run(...args);
      assert.equal(result.status, 0, result.stderr);
    },
    upstream: (pins) => {
      const file = path.join(directory, "upstream.lock.json");
      writeFileSync(file, JSON.stringify(pins));
      return file;
    }
  };
};

void test("links pinned sources and vendor packages from the Go module cache", (t) => {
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
  const istio = f.lockfile("istio.json", [
    {
      remote: "https://github.com/example/grafonnet.git",
      subdir: "gen/v11",
      version: older
    },
    { remote: "https://github.com/example/helpers.git", version: older }
  ]);

  f.succeed(
    f.upstream({ "kubernetes-mixin": `github.com/sigs/mixin@${older}` }),
    `shared=${f.root}/upstream/kubernetes-mixin/jsonnetfile.lock.json`,
    `istio=${istio}`
  );

  assert.equal(
    readlinkSync(path.join(f.root, "upstream", "kubernetes-mixin")),
    mixin
  );
  assert.equal(
    readlinkSync(
      path.join(
        f.root,
        "vendor",
        "istio",
        "github.com/example/grafonnet/gen/v11"
      )
    ),
    path.join(grafonnet, "gen/v11")
  );
  assert.equal(
    readlinkSync(
      path.join(f.root, "vendor", "istio", "github.com/example/helpers")
    ),
    helpers
  );
  assert.deepEqual(readdirSync(path.join(f.root, "vendor")), [
    "istio",
    "shared"
  ]);
  assert.equal(
    readFileSync(
      path.join(f.root, "upstream", "kubernetes-mixin", "mixin.libsonnet"),
      "utf-8"
    ),
    "{}"
  );
});

void test("keeps each locked revision and replaces an earlier tree", (t) => {
  const f = fixture(t);
  const previous = f.module(`github.com/example/grafonnet@${older}`, {
    "v11.libsonnet": "{}"
  });
  const current = f.module(`github.com/example/grafonnet@${newer}`, {
    "v12.libsonnet": "{}"
  });
  const upstream = f.upstream({});
  const grafonnet = { remote: "https://github.com/example/grafonnet" };
  const vendor = path.join(
    f.root,
    "vendor",
    "mixins",
    "github.com/example/grafonnet"
  );

  f.succeed(
    upstream,
    `mixins=${f.lockfile("both.json", [
      { ...grafonnet, subdir: "gen/v11", version: older },
      { ...grafonnet, subdir: "gen/v12", version: newer }
    ])}`
  );
  assert.equal(
    readlinkSync(path.join(vendor, "gen/v11")),
    path.join(previous, "gen/v11")
  );
  assert.equal(
    readlinkSync(path.join(vendor, "gen/v12")),
    path.join(current, "gen/v12")
  );

  f.succeed(
    upstream,
    `mixins=${f.lockfile("one.json", [{ ...grafonnet, subdir: "gen/v12", version: newer }])}`
  );
  assert.deepEqual(readdirSync(path.join(vendor, "gen")), ["v12"]);
  assert.equal(readdirSync(f.root).length, 3);
});

void test("refuses a directory that holds other files", (t) => {
  const f = fixture(t);
  mkdirSync(f.root, { recursive: true });
  writeFileSync(path.join(f.root, "keep"), "content");

  const stderr = f.fail(f.upstream({}));

  assert.match(
    stderr,
    /Refusing to manage .* which holds files that this script did not create/u
  );
  assert.equal(readFileSync(path.join(f.root, "keep"), "utf-8"), "content");
});

void test("fails with the Go error when a pinned module is unavailable", (t) => {
  const f = fixture(t);

  const stderr = f.fail(
    f.upstream({ "missing-mixin": `github.com/example/unavailable@${older}` })
  );

  assert.match(stderr, /go: example: module unavailable/u);
  assert.match(stderr, /github\.com\/example\/unavailable/u);
});
