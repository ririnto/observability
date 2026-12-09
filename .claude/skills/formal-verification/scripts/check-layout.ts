import { Buffer } from "node:buffer";
import { execFileSync, spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import { basename, dirname, extname, isAbsolute } from "node:path/posix";
import { argv, stderr } from "node:process";

import { isAlias, isScalar, parseDocument } from "yaml";

const root = ".claude/skills/formal-verification";
const modelName = "[a-z0-9]+(?:-[a-z0-9]+)*";
const assets = new RegExp(
  `^${root.replaceAll(".", "\\.")}/assets/${modelName}$`,
  "u"
);
const references = new RegExp(
  `^${root.replaceAll(".", "\\.")}/references/${modelName}$`,
  "u"
);
const scripts = new RegExp(
  `^${root.replaceAll(".", "\\.")}/scripts(?:/${modelName})?$`,
  "u"
);
const [commit] = argv.slice(2);
const gitOptions = {
  cwd: new URL("../../../../", import.meta.url),
  encoding: "utf-8" as const
};
const showObject = (object: string): string =>
  execFileSync("git", ["show", object], gitOptions);

const openBlobBatch = (revision: string | undefined) => {
  const child = spawn(
    "git",
    ["cat-file", "--batch=%(objecttype) %(objectsize)", "-z"],
    {
      cwd: gitOptions.cwd,
      stdio: ["pipe", "pipe", "inherit"]
    }
  );
  const closed = once(child, "close").catch(() => []);
  const fail = (error: Error) => {
    child.stdout.destroy(error);
  };
  child.once("error", fail);
  child.stdin.on("error", fail);
  let requireCleanExit = true;
  const readFrame = async (file: string): Promise<string | undefined> => {
    const object = `${revision ?? ""}:${file}`;
    child.stdin.write(`${object}\0`);
    const output: AsyncIterable<unknown> = child.stdout.iterator({
      destroyOnReturn: false
    });
    let header = Buffer.alloc(0);
    let remaining: number | undefined;
    const chunks: Buffer[] = [];
    let complete: string | undefined;
    for await (const value of output) {
      if (!Buffer.isBuffer(value)) {
        break;
      }
      let chunk = value;
      if (remaining === undefined) {
        header = Buffer.concat([header, chunk]);
        const newline = header.indexOf(10);
        if (newline !== -1) {
          const frame = header.toString("utf-8", 0, newline);
          const size = Number(/^blob (?<size>\d+)$/u.exec(frame)?.groups?.size);
          if (Number.isSafeInteger(size) && size <= 1024 * 1024) {
            remaining = size + 1;
            chunk = header.subarray(newline + 1);
          } else {
            return undefined;
          }
        }
      }
      if (remaining !== undefined) {
        chunks.push(chunk);
        remaining -= chunk.length;
        if (remaining === 0 && chunk.at(-1) === 10) {
          complete = Buffer.concat(chunks).subarray(0, -1).toString("utf-8");
          break;
        }
        if (remaining <= 0) {
          break;
        }
      }
    }
    if (complete === undefined) {
      throw new Error(
        `git cat-file could not read the tracked blob ${JSON.stringify(file)}.`
      );
    }
    return complete;
  };
  return {
    async read(file: string): Promise<string | undefined> {
      try {
        const contents = await readFrame(file);
        requireCleanExit = contents !== undefined;
        return contents;
      } catch (error) {
        requireCleanExit = false;
        throw error;
      }
    },
    async [Symbol.asyncDispose]() {
      child.stdin.end();
      child.stdout.destroy();
      const [status]: unknown[] = await closed;
      if (status !== 0 && requireCleanExit) {
        throw new Error("git cat-file did not exit successfully.");
      }
    }
  };
};
const gitSnapshot = (revision: string | undefined) => {
  const entries = (): Map<string, string> => {
    const modes = new Map<string, string>();
    const records = execFileSync(
      "git",
      revision === undefined
        ? ["ls-files", "--stage", "-z"]
        : ["ls-tree", "-r", "-z", revision],
      gitOptions
    );
    for (const { groups } of records.matchAll(
      /(?<mode>[0-7]{6}) [^\t\0]+\t(?<file>[^\0]+)\0/gu
    )) {
      if (groups?.mode !== undefined && groups.file !== undefined) {
        modes.set(groups.file, groups.mode);
      }
    }
    return modes;
  };
  const modes = entries();
  let batch: ReturnType<typeof openBlobBatch> | undefined;
  const readBlob = async (file: string): Promise<string> => {
    const object = `${revision ?? ""}:${file}`;
    if (modes.get(file) === "160000") {
      return showObject(object);
    }
    batch ??= openBlobBatch(revision);
    const contents = await batch.read(file);
    if (contents !== undefined) {
      return contents;
    }
    await batch[Symbol.asyncDispose]();
    batch = undefined;
    return showObject(object);
  };

  const shebangPaths = (): Set<string> => {
    // Limit each blob's output to a line number and the two matched bytes.
    const result = spawnSync(
      "git",
      [
        "grep",
        "--no-color",
        "--no-heading",
        "--no-break",
        "--no-column",
        "--no-textconv",
        "--text",
        "--basic-regexp",
        "--line-number",
        "--null",
        "--only-matching",
        "--max-count=1",
        "-e",
        "^#!",
        revision ?? "--cached",
        "--"
      ],
      gitOptions
    );
    if (result.error !== undefined) {
      throw result.error;
    }
    if (result.status !== 0 && result.status !== 1) {
      throw new Error(`git grep could not check shebangs: ${result.stderr}`);
    }
    const prefixLength = revision === undefined ? 0 : revision.length + 1;
    const firstLines = new Set<string>();
    for (const { groups } of result.stdout.matchAll(
      /(?<file>[^\0]+)\0(?<line>\d+)\0#!\n/gu
    )) {
      if (groups?.line === "1" && groups.file !== undefined) {
        firstLines.add(groups.file.slice(prefixLength));
      }
    }
    return firstLines;
  };

  return {
    modes,
    readBlob,
    shebangPaths,
    async [Symbol.asyncDispose]() {
      await batch?.[Symbol.asyncDispose]();
    }
  };
};
await using snapshot = gitSnapshot(commit);
const { modes } = snapshot;
const paths = [...modes.keys()];
const readPaths = async function* readPaths<T>(
  files: readonly string[],
  read: (file: string) => Promise<T>
) {
  for (const file of files) {
    yield read(file);
  }
};

const directories = new Set(["."]);
for (const file of paths) {
  let directory = dirname(file);
  while (!directories.has(directory)) {
    directories.add(directory);
    directory = dirname(directory);
  }
}

const isRegular = (file: string): boolean => {
  const mode = modes.get(file);
  return mode === "100644" || mode === "100755";
};

const linkTarget = async (file: string): Promise<string | undefined> => {
  if (modes.get(file) !== "120000") {
    return undefined;
  }
  const target = await snapshot.readBlob(file);
  if (target === "" || isAbsolute(target) || target.includes("\0")) {
    return undefined;
  }
  const parent = dirname(file);
  const resolved = parent === "." ? [] : parent.split("/");
  const parts = target.split("/");
  for (const [index, part] of parts.entries()) {
    if (part === "..") {
      if (resolved.pop() === undefined) {
        return undefined;
      }
    } else if (part.toLowerCase() === ".git") {
      return undefined;
    } else if (part !== "" && part !== ".") {
      resolved.push(part);
      if (index < parts.length - 1 && !directories.has(resolved.join("/"))) {
        return undefined;
      }
    }
  }
  return resolved.join("/");
};
const scriptSource = async (file: string): Promise<string | undefined> => {
  if (isRegular(file)) {
    return file;
  }
  const target = await linkTarget(file);
  return target !== undefined && isRegular(target) ? target : undefined;
};
const inSkill = (file: string): boolean => file.startsWith(`${root}/`);
const models = paths.filter((file) => extname(file) === ".tla");
const modelDirectories = new Set(models.map((file) => dirname(file)));
const modelPath = new RegExp(
  String.raw`(?<quote>["'\x60])(?:\.\./)+(?:assets|references)/(?<model>${modelName})(?:/[^"'\x60\r\n]+)?\k<quote>`,
  "gu"
);
const normalizeName = (name: string): string =>
  name.toLowerCase().replaceAll(/[-_]/gu, "");
const normalizedStem = (file: string): string =>
  normalizeName(basename(file, extname(file)));
const normalizedModelNames = new Set(models.map(normalizedStem));
const associatedWithModel = (file: string): boolean =>
  modelDirectories.has(dirname(file)) ||
  normalizedModelNames.has(normalizedStem(file));
const chartExtensions = new Set([".mmd", ".mnd"]);
const frontMatter =
  /^(?:\uFEFF)?---[ \t]*\r?\n(?<fields>[\s\S]*?)(?<=\n)(?:---|\.\.\.)[ \t]*(?:\r?\n|$)/u;
const chartTitle = (source: string): string | undefined => {
  const fields = frontMatter.exec(source)?.groups?.fields;
  if (fields === undefined) {
    return undefined;
  }
  const document = parseDocument(fields);
  if (document.errors.length > 0) {
    return undefined;
  }
  const title = document.get("title", true);
  const resolved = isAlias(title) ? title.resolve(document) : title;
  return isScalar(resolved) && typeof resolved.value === "string"
    ? resolved.value
    : undefined;
};
const resolveChart = async (file: string): Promise<string | undefined> => {
  if (inSkill(file) || associatedWithModel(file)) {
    return file;
  }
  const title = chartTitle(await snapshot.readBlob(file));
  return title !== undefined && normalizedModelNames.has(normalizeName(title))
    ? file
    : undefined;
};
const formalCharts = new Set<string>();
for await (const chart of readPaths(
  paths.filter((file) => chartExtensions.has(extname(file))),
  resolveChart
)) {
  if (chart !== undefined) {
    formalCharts.add(chart);
  }
}
const chartKey = (file: string): string =>
  `${dirname(file)}/${normalizedStem(file)}`;
const formalChartKeys = new Set([...formalCharts].map(chartKey));
const scriptExtensions = new Set([
  ".sh",
  ".bash",
  ".zsh",
  ".ksh",
  ".fish",
  ".py",
  ".rb",
  ".pl",
  ".php",
  ".lua",
  ".ps1",
  ".bat",
  ".cmd",
  ".r",
  ".jl",
  ".kts",
  ".gradle",
  ".groovy",
  ".js",
  ".mjs",
  ".cjs",
  ".jsx",
  ".ts",
  ".mts",
  ".cts",
  ".tsx"
]);
const scriptsWithShebang = snapshot.shebangPaths();
const tlcTool =
  /(?<![\w.-])(?:tlc2\.TLC|tla2tools(?:-[\w.-]+)?\.jar)(?![\w.-])/u;
const peleImport =
  /^\s*import\b(?:[^"'();]*?\bfrom)?\s*(?<quote>["'])pele\k<quote>/mu;
const peleImportCall =
  /(?<![\w$.])(?:import|require)\s*\(\s*(?<quote>["'`])pele\k<quote>\s*\)/u;
const modelReference =
  /(?<quote>["'`])(?<literal>[^"'`\r\n]+\.tla)\k<quote>|(?<![\w./-])(?<token>[\w./-]+\.tla)(?![\w./-])/gu;
const hasFormalSource = (source: string): boolean =>
  tlcTool.test(source) ||
  peleImport.test(source) ||
  peleImportCall.test(source) ||
  source.matchAll(modelReference).some(({ groups }) => {
    const reference = groups?.literal ?? groups?.token;
    return (
      reference !== undefined &&
      (reference.includes("/") ||
        normalizedModelNames.has(normalizedStem(reference)))
    );
  });

let invalid = false;
const report = (path: string, expected: string): void => {
  stderr.write(`${path}: expected ${expected}\n`);
  invalid = true;
};

for (const name of ["SKILL.md", "package.json"]) {
  if (!isRegular(`${root}/${name}`)) {
    report(`${root}/${name}`, "a tracked regular file at the skill root");
  }
}
if ((await linkTarget(".agents/skills")) !== ".claude/skills") {
  report(".agents/skills", "a symlink to .claude/skills");
}

for await (const { path, source } of readPaths(paths, async (file) => ({
  path: file,
  source: await scriptSource(file)
}))) {
  const directory = dirname(path);
  const extension = extname(path);
  const name = basename(path, extension);
  const inside = inSkill(path);
  if (
    extension === ".tla" ||
    (extension === ".cfg" && (inside || associatedWithModel(path)))
  ) {
    if (!assets.test(directory)) {
      report(path, `${root}/assets/<model>/${basename(path)}`);
    }
  } else if (
    (inside && basename(path) === "README.md") ||
    formalCharts.has(path) ||
    (extension === ".svg" &&
      (inside ||
        modelDirectories.has(directory) ||
        formalChartKeys.has(chartKey(path))))
  ) {
    if (!references.test(directory) || extension === ".mnd") {
      report(
        path,
        `${root}/references/<model>/${name}${extension === ".mnd" ? ".mmd" : extension}`
      );
    }
  } else if (
    (scriptExtensions.has(extension) ||
      (source !== undefined && scriptsWithShebang.has(source))) &&
    (!scripts.test(directory) || extension !== ".ts") &&
    (inside ||
      (source !== undefined &&
        hasFormalSource(await snapshot.readBlob(source))))
  ) {
    report(
      path,
      `${root}/scripts/${name}.ts or ${root}/scripts/<model>/${name}.ts`
    );
  } else if (
    directory === `${root}/scripts` &&
    extension === ".ts" &&
    source !== undefined
  ) {
    const owners = new Set<string>();
    const content = await snapshot.readBlob(source);
    for (const { groups } of content.matchAll(modelPath)) {
      const model = groups?.model;
      if (
        model !== undefined &&
        modelDirectories.has(`${root}/assets/${model}`)
      ) {
        owners.add(model);
      }
    }
    const [owner] = owners;
    if (owner !== undefined && owners.size === 1) {
      report(path, `${root}/scripts/${owner}/${basename(path)}`);
    }
  }
}

if (invalid) {
  process.exitCode = 1;
}
