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
import { dirname, join, resolve } from "node:path";

const marker = ".jsonnet-inputs";
const commit = /^[0-9a-f]{40}$/;
const github = /^https:\/\/github\.com\/([^/]+\/[^/]+?)(?:\.git)?$/;
const segment = /^[a-z0-9-]+$/;

type Value = Record<string, unknown>;

function object(value: unknown, what: string): Value {
  if (typeof value !== "object" || value === null || Array.isArray(value)) {
    throw new Error(`Expected ${what} to be an object.`);
  }
  return value as Value;
}

function text(value: unknown, what: string): string {
  if (typeof value !== "string") {
    throw new Error(`Expected ${what} to be text.`);
  }
  return value;
}

function read(path: string): Value {
  return object(JSON.parse(readFileSync(path, "utf-8")), path);
}

function plant(root: string, tree: string, links: Map<string, string>): void {
  const live = join(root, tree);
  const staged = join(root, `.${tree.replaceAll("/", "-")}.staging`);
  rmSync(staged, { recursive: true, force: true });
  mkdirSync(staged, { recursive: true });
  for (const [path, target] of links) {
    mkdirSync(dirname(join(staged, path)), { recursive: true });
    symlinkSync(target, join(staged, path), "dir");
  }
  rmSync(live, { recursive: true, force: true });
  mkdirSync(dirname(live), { recursive: true });
  renameSync(staged, live);
}

function pin(value: unknown, alias: string, path: string): string {
  if (
    typeof value !== "string" ||
    !segment.test(alias) ||
    value.indexOf("@") < 1 ||
    !commit.test(value.slice(value.indexOf("@") + 1))
  ) {
    throw new Error(`Expected ${path} to pin ${alias} to a module commit.`);
  }
  return value;
}

function dependencies(lockfile: string): Map<string, string> {
  const list = read(lockfile).dependencies;
  if (!Array.isArray(list)) {
    throw new Error(`Expected ${lockfile} to list dependencies.`);
  }
  const links = new Map<string, string>();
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
    if (
      origin === null ||
      !commit.test(version) ||
      subdir.startsWith("/") ||
      subdir.split("/").includes("..")
    ) {
      throw new Error(
        `Expected ${lockfile} to pin each dependency to a GitHub commit.`
      );
    }
    const repository = `github.com/${origin[1]}`;
    const path = [repository, subdir].filter((part) => part !== "").join("/");
    const target = join(cacheDirectory(`${repository}@${version}`), subdir);
    if (links.has(path) && links.get(path) !== target) {
      throw new Error(`Expected ${lockfile} to pin one revision for ${path}.`);
    }
    links.set(path, target);
  }
  return links;
}

const [rootArgument, upstreamPath, ...vendors] = process.argv.slice(2);
const root = resolve(rootArgument ?? "");

const scratch = mkdtempSync(join(tmpdir(), "jsonnet-inputs-"));
process.on("exit", () => rmSync(scratch, { recursive: true, force: true }));
const directories = new Map<string, string>();

function cacheDirectory(query: string): string {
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
}

function main(): void {
  if (rootArgument === undefined || upstreamPath === undefined) {
    throw new Error(
      "Usage: node scripts/link-jsonnet-inputs.ts ROOT UPSTREAM.lock.json [SET=lockfile ...]"
    );
  }
  if (
    existsSync(root) &&
    readdirSync(root).length > 0 &&
    !existsSync(join(root, marker))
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
    plant(root, join("vendor", set), dependencies(vendor.slice(separator + 1)));
  }
  writeFileSync(join(root, marker), "");
}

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
