# Node Exporter textfile alert

A firing textfile alert during a scrape outage can send the operator to investigate the collector instead of the failed scrape.

## Run the check

```sh
pnpm --filter @observability/formal-verification check:node-textfile
```

Install the workspace dependencies with `pnpm install --frozen-lockfile` to get the TLC CLI and native runtime.

The workspace install also provides [`@lean-plugin/cli`](https://github.com/ririnto/lean-plugin/blob/main/docs/cli.md) and its pinned Lean runtime.
Use Bubblewrap on Linux or `/usr/bin/sandbox-exec` on macOS.
The plugin checks the [Lake project](../../assets/node-textfile/lakefile.toml) in a sandbox, audits its axioms, and replays the export against the Lean kernel.
CI runs the same command in the separate Lean proof job.
Run the proof separately from the timed repository check:

```sh
pnpm --filter @observability/formal-verification check:lean
```

## Source mapping

| Model | Source |
| --- | --- |
| Eligible evaluation | [`nodeTextfileError` and `nodeReachable`](../../../../../mixins/targets.libsonnet) join the error and reachability signals. |
| Consecutive eligible evaluations | Compare [the model constant](../../assets/node-textfile/NodeTextfile.cfg) with the [alert hold and group interval](../../../../../mixins/alerts.libsonnet). |
| Clear or reset | The first eligible evaluation starts the timer at minute zero, and a single ineligible evaluation resets it. |

The [model](../../assets/node-textfile/NodeTextfile.tla) checks the relationship between the streak and the eligibility window.
The [replay](../../scripts/node-textfile/check.ts) checks how the real rule handles explicit staleness and missing samples for either signal.
During a gap, the alert clears once the last sample ages past the [Prometheus 2.43.0 default lookback](https://github.com/prometheus/prometheus/blob/v2.43.0/promql/engine.go#L55).
The replay also checks that returning samples start a fresh hold.
The [Lean proof](../../assets/node-textfile/NodeTextfile.lean) proves for every finite evaluation history and every hold that the alert fires exactly when the required most recent evaluations are all eligible.
It also proves an unreachable evaluation resets the streak even when the error signal is present.
The first eligible evaluation is minute zero, so a five-minute hold at one-minute evaluations needs six consecutive samples.
The model receives the reachability and error booleans after Prometheus evaluates the query, so it does not interpret PromQL or rule out a mismatched translation.
The replay covers that boundary.
Scrape jitter and Alertmanager delivery are outside the check.

## Check a counterexample

In a scratch copy of the Lean proof, remove the reachability conjunct from `eligible` and rerun the proof.
Lean rejects `unreachable_resets`.
To test the invariant in a scratch TLC model, replace the streak reset in `Ineligible` with `streak' = streak`.
TLC finds a history where the counter reaches six despite an ineligible evaluation in the last six ticks.
To test the replay in a scratch checkout, remove the `nodeReachable` conjunct from `nodeTextfileError` in `mixins/targets.libsonnet` and run the check.
TLC still verifies the model, but `promtool` reports an alert firing while the exporter is unreachable.

## Regenerate the statechart

![NodeTextfile statechart](statechart.svg)

The [Mermaid source](statechart.mmd) omits evaluations that stay in the same display state.
If a model change moves a transition, update it and run `pnpm --filter @observability/formal-verification render:statecharts`.
