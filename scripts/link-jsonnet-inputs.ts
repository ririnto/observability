/// <reference types="node" />

import { execFileSync } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  renameSync,
  rmSync,
  symlinkSync,
  writeFileSync
} from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";

const marker = ".jsonnet-inputs";
const commit = /^[0-9a-f]{40}$/u;
const github =
  /^https:\/\/github\.com\/(?<repository>[^/]+\/[^/]+?)(?:\.git)?$/u;
const segment = /^[a-z0-9-]+$/u;
const [rootArgument, upstreamPath, ...vendors] = process.argv.slice(2);

type Value = Record<string, unknown>;

const isValue = (value: unknown): value is Value =>
  typeof value === "object" && value !== null && !Array.isArray(value);

const object = (value: unknown, what: string): Value => {
  if (!isValue(value)) {
    throw new TypeError(`Expected ${what} to be an object.`);
  }
  return value;
};

const text = (value: unknown, what: string): string => {
  if (typeof value !== "string") {
    throw new TypeError(`Expected ${what} to be text.`);
  }
  return value;
};

const read = (file: string): Value =>
  object(JSON.parse(readFileSync(file, "utf-8")), file);

const plant = (
  root: string,
  tree: string,
  links: Map<string, string>
): void => {
  const live = path.join(root, tree);
  const staged = path.join(root, `.${tree.replaceAll("/", "-")}.staging`);
  rmSync(staged, { recursive: true, force: true });
  mkdirSync(staged, { recursive: true });
  for (const [link, target] of links) {
    mkdirSync(path.dirname(path.join(staged, link)), { recursive: true });
    symlinkSync(target, path.join(staged, link), "dir");
  }
  rmSync(live, { recursive: true, force: true });
  mkdirSync(path.dirname(live), { recursive: true });
  renameSync(staged, live);
};

const scratch = mkdtempSync(path.join(tmpdir(), "jsonnet-inputs-"));
process.on("exit", () => {
  rmSync(scratch, { recursive: true, force: true });
});
const directories = new Map<string, string>();

// Returns the cache directory of `module@commit`. The Go toolchain downloads the module when the cache lacks it.
const cacheDirectory = (query: string): string => {
  const cached = directories.get(query);
  if (cached !== undefined) {
    return cached;
  }
  const output = execFileSync("go", ["mod", "download", "-json", query], {
    cwd: scratch,
    encoding: "utf-8",
    stdio: ["ignore", "pipe", "pipe"]
  });
  const directory = text(
    object(JSON.parse(output), `output of go for ${query}`).Dir,
    `directory of ${query}`
  );
  directories.set(query, directory);
  return directory;
};

const pin = (value: unknown, alias: string, file: string): string => {
  const query = text(value, `pin for ${alias} in ${file}`);
  const separator = query.indexOf("@");
  if (
    !segment.test(alias) ||
    separator < 1 ||
    !commit.test(query.slice(separator + 1))
  ) {
    throw new Error(`Expected ${file} to pin ${alias} to a module commit.`);
  }
  return query;
};

const links = (lockfile: string): Map<string, string> => {
  const list = read(lockfile).dependencies;
  if (!Array.isArray(list)) {
    throw new TypeError(`Expected ${lockfile} to list dependencies.`);
  }
  const vendor = new Map<string, string>();
  for (const entry of list) {
    const dependency = object(entry, `dependency of ${lockfile}`);
    const source = object(
      dependency.source,
      `source of a ${lockfile} dependency`
    );
    const git = object(source.git, `source git of a ${lockfile} dependency`);
    const origin = github.exec(text(git.remote, "dependency remote"));
    const subdir = text(git.subdir, "dependency subdir");
    const version = text(dependency.version, "dependency version");
    const repository = origin?.groups?.repository;
    if (
      repository === undefined ||
      !commit.test(version) ||
      subdir.startsWith("/") ||
      subdir.split("/").includes("..")
    ) {
      throw new Error(
        `Expected ${lockfile} to pin each dependency to a GitHub commit.`
      );
    }
    const modulePath = `github.com/${repository}`;
    const importPath = [modulePath, subdir]
      .filter((part) => part !== "")
      .join("/");
    const target = path.join(
      cacheDirectory(`${modulePath}@${version}`),
      subdir
    );
    if (vendor.has(importPath) && vendor.get(importPath) !== target) {
      throw new Error(
        `Expected ${lockfile} to pin one revision for ${importPath}.`
      );
    }
    vendor.set(importPath, target);
  }
  return vendor;
};

const main = (): void => {
  if (rootArgument === undefined || upstreamPath === undefined) {
    throw new Error(
      "Usage: node scripts/link-jsonnet-inputs.ts ROOT UPSTREAM.lock.json [SET=lockfile ...]"
    );
  }
  const root = path.resolve(rootArgument);
  if (
    existsSync(root) &&
    readdirSync(root).length > 0 &&
    !existsSync(path.join(root, marker))
  ) {
    throw new Error(
      `Refusing to manage ${root}, which holds files that this script did not create.`
    );
  }
  mkdirSync(root, { recursive: true });

  const upstream = new Map<string, string>();
  for (const [alias, value] of Object.entries(read(upstreamPath))) {
    upstream.set(alias, cacheDirectory(pin(value, alias, upstreamPath)));
  }
  plant(root, "upstream", upstream);

  for (const vendor of vendors) {
    const separator = vendor.indexOf("=");
    const set = vendor.slice(0, separator);
    if (separator < 1 || !segment.test(set)) {
      throw new Error(`Expected ${vendor} to be SET=lockfile.`);
    }
    plant(root, path.join("vendor", set), links(vendor.slice(separator + 1)));
  }
  writeFileSync(path.join(root, marker), "");
};

try {
  main();
} catch (error) {
  const stderr =
    error instanceof Error &&
    "stderr" in error &&
    typeof error.stderr === "string"
      ? `${error.stderr.trim()}\n`
      : "";
  process.stderr.write(
    `${stderr}${error instanceof Error ? error.message : String(error)}\n`
  );
  process.exitCode = 1;
}
