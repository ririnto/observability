import { readFileSync, readdirSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

import { execa } from "execa";
import { describe, test } from "vitest";

const root = fileURLToPath(new URL("../../", import.meta.url));
const read = (file: string): string =>
  readFileSync(path.resolve(root, file), "utf-8");
const tracked = async (...patterns: string[]) => {
  const { stdout } = await execa(
    "git",
    [
      "ls-files",
      "--cached",
      "--others",
      "--exclude-standard",
      "--deduplicate",
      "-z",
      "--",
      ...patterns
    ],
    { cwd: root, timeout: 30_000 }
  );
  return stdout.split("\0").filter(Boolean);
};
const dashboards = await tracked("rendered/*-dashboards/*.json");
const isRecord = (value: unknown): value is Record<string, unknown> =>
  typeof value === "object" && value !== null && !Array.isArray(value);
const records = (value: unknown): Record<string, unknown>[] => {
  if (!Array.isArray(value) || !value.every(isRecord)) {
    throw new TypeError("Expected a list of objects");
  }
  return value;
};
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

describe.concurrent("repository contracts", () => {
  test("every retained license is recorded in docs/design.md", ({ expect }) => {
    const design = read("docs/design.md");
    expect(
      readdirSync(path.resolve(root, "licenses")).filter(
        (file) => !design.includes(file)
      )
    ).toEqual([]);
  });

  test.for(dashboards)(
    "classic Grafana panels do not overlap in %s",
    (file, { expect }) => {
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
  );

  test("rendered dashboard series colors keep 3:1 contrast on light and dark Grafana backgrounds", ({
    expect
  }) => {
    const dashboard: unknown = JSON.parse(
      read("rendered/static-dashboards/static-targets.json")
    );
    if (!isRecord(dashboard)) {
      throw new TypeError("Expected the static targets dashboard");
    }
    const panels = records(dashboard.panels).filter(
      (panel) =>
        panel.type === "timeseries" && records(panel.targets).length > 1
    );
    expect(panels.length).toBeGreaterThan(0);
    for (const panel of panels) {
      if (!isRecord(panel.fieldConfig)) {
        throw new TypeError("Expected a panel with field configuration");
      }
      const legends = records(panel.targets).map(
        ({ legendFormat }) => legendFormat
      );
      const series = records(panel.fieldConfig.overrides).flatMap(
        ({ matcher, properties }) => {
          const color = records(properties).find(({ id }) => id === "color");
          if (!color) {
            return [];
          }
          if (
            !isRecord(matcher) ||
            matcher.id !== "byName" ||
            !isRecord(color.value) ||
            color.value.mode !== "fixed" ||
            typeof color.value.fixedColor !== "string" ||
            !/^#[0-9a-f]{6}$/iu.test(color.value.fixedColor)
          ) {
            throw new TypeError(
              "Expected a named series with a fixed hex color"
            );
          }
          return [
            {
              name: matcher.options,
              color: color.value.fixedColor.toLowerCase()
            }
          ];
        }
      );
      expect(new Set(legends).size).toBe(legends.length);
      expect(series).toHaveLength(legends.length);
      expect(new Set(series.map(({ name }) => name))).toEqual(new Set(legends));
      expect(new Set(series.map(({ color }) => color)).size).toBe(
        series.length
      );
      for (const { color } of series) {
        for (const background of ["#ffffff", "#181b1f"]) {
          expect(
            contrast(color, background),
            `${color} on ${background}`
          ).toBeGreaterThanOrEqual(3);
        }
      }
    }
  });
});
