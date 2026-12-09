import { execFileSync, spawnSync } from "node:child_process";
import { cpSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

import { parseDocument } from "yaml";

const toolDirectory = process.argv.at(2);
if (toolDirectory === undefined) {
  throw new Error("Run go tool task check:node-textfile.");
}

const configuredJar = process.env.TLA2TOOLS;
const jar =
  configuredJar === undefined || configuredJar === ""
    ? fileURLToPath(import.meta.resolve("tla-chaos-loop/tools/tla2tools.jar"))
    : configuredJar;

const model = path.resolve(import.meta.dirname, "../../assets/node-textfile");
const root = path.resolve(import.meta.dirname, "../../../../..");
const holdMinutes = 5;
const samplesPerHistory = holdMinutes + 2;
const evaluationInterval = "1m";
const alert = "NodeTextFileCollectorScrapeError";
const firing = `count by (job, instance) (ALERTS{alertname="${alert}",alertstate="firing"})`;

if (spawnSync("java", ["-version"], { stdio: "ignore" }).error !== undefined) {
  throw new Error(
    "Java is required to run TLC. Install a JDK or add it to PATH before running this check."
  );
}

const scratch = mkdtempSync(path.join(tmpdir(), "node-textfile-"));
try {
  const scratchModel = path.join(scratch, "model");
  cpSync(model, scratchModel, { recursive: true });
  execFileSync(
    "java",
    [
      "-XX:+UseParallelGC",
      `-Djava.io.tmpdir=${scratch}`,
      "-cp",
      path.resolve(jar),
      "tlc2.TLC",
      "-workers",
      "1",
      "-metadir",
      path.join(scratch, "states"),
      "-config",
      "NodeTextfile.cfg",
      "NodeTextfile.tla"
    ],
    { cwd: scratchModel, stdio: "inherit" }
  );

  const rules = execFileSync(
    path.join(toolDirectory, "jsonnet"),
    [
      "-S",
      "-J",
      "mixins",
      "-e",
      '(import "static-targets.libsonnet")["prometheus-rules.yaml"]'
    ],
    { cwd: root, encoding: "utf-8" }
  );
  const renderedInterval: unknown = parseDocument(rules).getIn([
    "groups",
    0,
    "interval"
  ]);
  if (renderedInterval !== evaluationInterval) {
    throw new Error(
      `Expected ${evaluationInterval} rule interval, got ${String(renderedInterval)}.`
    );
  }
  const ruleFile = path.join(scratch, "prometheus-rules.yaml");
  writeFileSync(ruleFile, rules);

  const always = `1x${samplesPerHistory - 1}`;
  const throughHold = `1x${holdMinutes}`;
  const inputSeries = [
    {
      series: 'up{job="node-exporter",instance="other"}',
      values: always
    }
  ];
  const assertions = Array.from({ length: samplesPerHistory }, (_, minute) => ({
    eval_time: `${minute}m`,
    exp_samples: new Array<{ labels: string; value: number }>(),
    expr: firing
  }));
  const requiredStreak = "1".repeat(holdMinutes + 1);
  for (let pattern = 0; pattern < 2 ** samplesPerHistory; pattern += 1) {
    const history = pattern.toString(2).padStart(samplesPerHistory, "0");
    const series = Array.from({ length: samplesPerHistory }, (_, minute) =>
      history.charAt(minute)
    ).join(" ");
    for (const [cause, up, collector] of [
      ["reachability", series, always],
      ["collector-error", always, series]
    ]) {
      const instance = `${cause}-${history}`;
      const labels = `{instance="${instance}",job="node-exporter"}`;
      inputSeries.push(
        { series: `up${labels}`, values: up },
        { series: `node_textfile_scrape_error${labels}`, values: collector }
      );
      for (const [minute, assertion] of assertions.entries()) {
        if (history.slice(0, minute + 1).endsWith(requiredStreak)) {
          assertion.exp_samples.push({ labels, value: 1 });
        }
      }
    }
  }

  for (const [cause, up, collector, firesAtLastTick] of [
    ["stale-scrape", `${throughHold} stale`, always, false],
    ["stale-collector", always, `${throughHold} stale`, false],
    ["missing-scrape-sample", `${throughHold} _`, always, true],
    ["missing-collector-sample", always, `${throughHold} _`, true]
  ] as const) {
    const labels = `{instance="${cause}",job="node-exporter"}`;
    inputSeries.push(
      { series: `up${labels}`, values: up },
      { series: `node_textfile_scrape_error${labels}`, values: collector }
    );
    for (const [minute, assertion] of assertions.entries()) {
      if (minute === holdMinutes || (minute > holdMinutes && firesAtLastTick)) {
        assertion.exp_samples.push({ labels, value: 1 });
      }
    }
  }

  const fixture = path.join(scratch, "node-textfile.json");
  writeFileSync(
    fixture,
    JSON.stringify({
      evaluation_interval: evaluationInterval,
      rule_files: [ruleFile],
      tests: [{ input_series: inputSeries, promql_expr_test: assertions }]
    })
  );
  execFileSync(
    path.join(toolDirectory, "promtool"),
    ["test", "rules", fixture],
    {
      cwd: root,
      stdio: "inherit"
    }
  );
} finally {
  rmSync(scratch, { force: true, recursive: true });
}
