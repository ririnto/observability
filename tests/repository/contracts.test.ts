import { execFileSync } from "node:child_process";
import { readFileSync, readdirSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

import { describe, expect, test } from "vitest";

const root = fileURLToPath(new URL("../../", import.meta.url));
const read = (file: string): string =>
  readFileSync(path.resolve(root, file), "utf-8");
const tracked = (pattern: string): string[] =>
  execFileSync(
    "git",
    [
      "ls-files",
      "--cached",
      "--others",
      "--exclude-standard",
      "-z",
      "--",
      pattern
    ],
    { cwd: root, encoding: "utf-8" }
  )
    .split("\0")
    .filter((file) => file !== "");
const named = (items: readonly string[], text: string): string[] =>
  items.filter(
    (item) =>
      !new RegExp(
        `(?<![\\w/-])${item.replaceAll("/", "\\/")}(?![\\w-])`,
        "u"
      ).test(text)
  );

const channel = (value: number): number => {
  const scaled = value / 255;
  return scaled <= 0.04045 ? scaled / 12.92 : ((scaled + 0.055) / 1.055) ** 2.4;
};
const luminance = (color: string): number => {
  const [r, g, b] = [1, 3, 5].map((offset) =>
    channel(Number.parseInt(color.slice(offset, offset + 2), 16))
  );
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
};
const contrast = (first: string, second: string): number => {
  const a = luminance(first);
  const b = luminance(second);
  return (Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05);
};

const parsePanel = (value: unknown) => {
  if (
    typeof value !== "object" ||
    value === null ||
    !("title" in value) ||
    typeof value.title !== "string" ||
    !("gridPos" in value) ||
    typeof value.gridPos !== "object" ||
    value.gridPos === null
  ) {
    throw new TypeError("Expected a panel with a title and a grid position");
  }
  const box = value.gridPos;
  if (
    ("x" in box && typeof box.x !== "number") ||
    !("y" in box) ||
    typeof box.y !== "number" ||
    !("w" in box) ||
    typeof box.w !== "number" ||
    !("h" in box) ||
    typeof box.h !== "number"
  ) {
    throw new TypeError("Expected numeric panel grid coordinates");
  }
  return {
    title: value.title,
    gridPos: {
      x: "x" in box && typeof box.x === "number" ? box.x : 0,
      y: box.y,
      w: box.w,
      h: box.h
    }
  };
};

const isMarkdownRule = (value: unknown): boolean =>
  typeof value === "object" &&
  value !== null &&
  "function" in value &&
  typeof value.function === "function" &&
  "names" in value &&
  Array.isArray(value.names);

describe("repository contracts", () => {
  test("custom lint rules have their own modules", async () => {
    const modules = await Promise.all(
      [...new Set([...tracked("rules/*.ts"), ...tracked("plugins/*.ts")])].map(
        async (file) => {
          const exports: unknown = await import(
            pathToFileURL(path.resolve(root, file)).href
          );
          return { exports, file };
        }
      )
    );
    const ruleModules = new Map<object, string>();
    const plugins = new Map<string, object>();
    for (const { exports, file } of modules) {
      if (typeof exports !== "object" || exports === null) {
        throw new TypeError(`Expected a module at ${file}`);
      }
      if (file.startsWith("rules/") && Object.hasOwn(exports, "default")) {
        expect(
          "default" in exports && isMarkdownRule(exports.default),
          `${file} must default-export one Markdownlint rule`
        ).toBe(true);
      }
      const values: unknown[] = Object.values(exports);
      for (const value of values) {
        if (typeof value !== "object" || value === null) {
          continue;
        }
        if ("create" in value || isMarkdownRule(value)) {
          expect(
            Object.keys(exports),
            `${file} must export only its rule`
          ).toEqual(["default"]);
          expect(
            ruleModules.get(value),
            `${file} re-exports a rule`
          ).toBeUndefined();
          ruleModules.set(value, file);
        }
        if (
          "rules" in value &&
          typeof value.rules === "object" &&
          value.rules !== null
        ) {
          plugins.set(file, value.rules);
        }
      }
    }
    for (const [file, rules] of plugins) {
      const entries: [string, unknown][] = Object.entries(rules);
      for (const [name, rule] of entries) {
        expect(
          typeof rule === "object" && rule !== null && ruleModules.has(rule),
          `${file}: ${name} must come from a separate rule module`
        ).toBe(true);
      }
    }
  });

  test("every scrape job that the mixins select is named in a Markdown document", () => {
    const sources = tracked("mixins/*")
      .filter((file) => /\.libsonnet$|\.jsonnet$/u.test(file))
      .map(read)
      .join("\n");
    const jobs = [
      ...new Set(
        [...sources.matchAll(/job="(?<job>[a-z0-9][a-z0-9/_-]*)"/gu)].map(
          (match) => match.groups?.job ?? ""
        )
      )
    ].toSorted();
    expect(jobs.length).toBeGreaterThan(0);
    const prose = tracked("*.md").map(read).join("\n");
    expect(named(jobs, prose)).toEqual([]);
  });

  test("every retained license is recorded in docs/design.md", () => {
    const design = read("docs/design.md");
    expect(
      readdirSync(path.resolve(root, "licenses")).filter(
        (file) => !design.includes(file)
      )
    ).toEqual([]);
  });

  test("classic Grafana panels do not overlap on the same grid", () => {
    for (const file of tracked("rendered/*-dashboards/*.json")) {
      const dashboard: unknown = JSON.parse(read(file));
      if (
        typeof dashboard !== "object" ||
        dashboard === null ||
        !("panels" in dashboard) ||
        !Array.isArray(dashboard.panels)
      ) {
        throw new TypeError(`Expected a Classic dashboard in ${file}`);
      }
      const panels = dashboard.panels.map(parsePanel);
      for (const [index, first] of panels.entries()) {
        const a = first.gridPos;
        for (const second of panels.slice(index + 1)) {
          const b = second.gridPos;
          const overlaps =
            a.x < b.x + b.w &&
            b.x < a.x + a.w &&
            a.y < b.y + b.h &&
            b.y < a.y + a.h;
          expect(overlaps, `${file}: ${first.title} and ${second.title}`).toBe(
            false
          );
        }
      }
    }
  });

  test("dashboard series colors keep 3:1 contrast on light and dark Grafana backgrounds", () => {
    const colors = [
      ...read("mixins/targets.libsonnet").matchAll(
        /color:\s*'(?<color>#[0-9A-Fa-f]{6})'/gu
      )
    ].map((match) => match.groups?.color ?? "");
    expect(colors.length).toBeGreaterThanOrEqual(2);
    for (const color of colors) {
      for (const background of ["#ffffff", "#181b1f"]) {
        expect(
          contrast(color, background),
          `${color} on ${background}`
        ).toBeGreaterThanOrEqual(3);
      }
    }
  });
});
