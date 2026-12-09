import { execFileSync } from "node:child_process";
import { readFileSync, readdirSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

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

describe("repository contracts", () => {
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
    interface Panel {
      gridPos: { h: number; w: number; x: number; y: number };
      title: string;
    }
    for (const file of tracked("rendered/*-dashboards/*.json")) {
      const { panels } = JSON.parse(read(file)) as { panels: Panel[] };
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
