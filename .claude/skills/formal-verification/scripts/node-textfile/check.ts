import { execFileSync } from "node:child_process";
import { cpSync, mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";

import { isMap, isSeq, parseDocument } from "yaml";

const model = path.resolve(import.meta.dirname, "../../assets/node-textfile");
const root = path.resolve(import.meta.dirname, "../../../../..");
const holdMinutes = 5;
const lookbackMinutes = 5;
const samplesPerHistory = holdMinutes + 2;
const evaluationInterval = "1m";
const alert = "NodeTextFileCollectorScrapeError";
const firing = `count by (job, instance) (ALERTS{alertname="${alert}",alertstate="firing"})`;

const scratch = mkdtempSync(path.join(tmpdir(), "node-textfile-"));
try {
  const scratchModel = path.join(scratch, "model");
  cpSync(model, scratchModel, { recursive: true });
  execFileSync(
    path.resolve(import.meta.dirname, "../../node_modules/.bin/tlaplus"),
    [
      "check",
      "NodeTextfile.tla",
      "--config",
      "NodeTextfile.cfg",
      `--java-option=-Djava.io.tmpdir=${scratch}`,
      "--",
      "-workers",
      "1",
      "-metadir",
      path.join(scratch, "states")
    ],
    { cwd: scratchModel, stdio: "inherit" }
  );

  const rules = execFileSync(
    "go",
    [
      "tool",
      "jsonnet",
      "-S",
      "-J",
      "mixins",
      "-e",
      '(import "static-targets.libsonnet")["prometheus-rules.yaml"]'
    ],
    { cwd: root, encoding: "utf-8" }
  );
  const groups = parseDocument(rules).get("groups");
  const owningGroup = isSeq(groups)
    ? groups.items.filter(isMap).find((group) => {
        const groupRules = group.get("rules");
        return (
          isSeq(groupRules) &&
          groupRules.items.some(
            (rule) => isMap(rule) && rule.get("alert") === alert
          )
        );
      })
    : undefined;
  const renderedInterval = owningGroup?.get("interval");
  if (renderedInterval !== evaluationInterval) {
    throw new Error(
      `Expected ${evaluationInterval} rule interval, got ${String(renderedInterval)}.`
    );
  }
  const job = execFileSync(
    "go",
    [
      "tool",
      "jsonnet",
      "-S",
      "-J",
      "mixins",
      "-e",
      '(import "jobs.libsonnet").selector("node-exporter")'
    ],
    { cwd: root, encoding: "utf-8" }
  ).trimEnd();
  const ruleFile = path.join(scratch, "prometheus-rules.yaml");
  writeFileSync(ruleFile, rules);

  const always = `1x${samplesPerHistory - 1}`;
  const throughHold = `1x${holdMinutes}`;
  const inputSeries = [
    {
      series: `up{${job},instance="other"}`,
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
      const labels = `{instance="${instance}",${job}}`;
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

  for (const [cause, up, collector] of [
    ["stale-scrape", `${throughHold} stale`, always],
    ["stale-collector", always, `${throughHold} stale`]
  ] as const) {
    const labels = `{instance="${cause}",${job}}`;
    inputSeries.push(
      { series: `up${labels}`, values: up },
      { series: `node_textfile_scrape_error${labels}`, values: collector }
    );
    for (const [minute, assertion] of assertions.entries()) {
      if (minute === holdMinutes) {
        assertion.exp_samples.push({ labels, value: 1 });
      }
    }
  }

  const lastLookbackMinute = holdMinutes + lookbackMinutes;
  const missing = Array.from({ length: lookbackMinutes + 1 }, () => "_").join(
    " "
  );
  const resumesAt = lastLookbackMinute + 2;
  const firesAgainAt = resumesAt + holdMinutes;
  const interrupted = `${throughHold} ${missing} ${throughHold}`;
  const continuous = `1x${firesAgainAt}`;
  const gaps = (
    [
      ["missing-scrape-samples", interrupted, continuous],
      ["missing-collector-samples", continuous, interrupted]
    ] as const
  ).map(([instance, up, collector]) => ({
    collector,
    labels: `{instance="${instance}",${job}}`,
    up
  }));

  const fixture = path.join(scratch, "node-textfile.json");
  writeFileSync(
    fixture,
    JSON.stringify({
      evaluation_interval: evaluationInterval,
      rule_files: [ruleFile],
      tests: [
        {
          interval: evaluationInterval,
          input_series: inputSeries,
          promql_expr_test: assertions
        },
        {
          interval: evaluationInterval,
          input_series: gaps.flatMap(({ collector, labels, up }) => [
            { series: `up${labels}`, values: up },
            { series: `node_textfile_scrape_error${labels}`, values: collector }
          ]),
          promql_expr_test: Array.from(
            { length: firesAgainAt + 1 },
            (_, minute) => ({
              eval_time: `${minute}m`,
              exp_samples:
                (minute >= holdMinutes && minute <= lastLookbackMinute) ||
                minute === firesAgainAt
                  ? gaps.map(({ labels }) => ({ labels, value: 1 }))
                  : [],
              expr: firing
            })
          )
        }
      ]
    })
  );
  execFileSync("go", ["tool", "promtool", "test", "rules", fixture], {
    cwd: root,
    stdio: "inherit"
  });
} finally {
  rmSync(scratch, { force: true, recursive: true });
}
