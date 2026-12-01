# Node Exporter textfile alert

`NodeTextFileCollectorScrapeError` fires when Prometheus observes a reachable Node Exporter with a textfile collector error from the first qualifying evaluation through five elapsed minutes.
An ineligible evaluation clears a firing alert and resets a pending alert.
A firing alert during a scrape outage can send the operator to investigate the collector instead of the failed scrape.

## Run the check

Install the repository dependencies with `pnpm install --frozen-lockfile`.
Install Java.
Run this command from the repository root to use the TLC jar bundled with `tla-chaos-loop`.

```sh
pnpm --filter @observability/formal-verification check:node-textfile
```

Set `TLA2TOOLS` to an alternate jar path to override the bundled jar.
The root and skill check suites also run this check.
TLC checks the model's invariants.
The same command regenerates the rules in a temporary directory and checks the declared group interval.
It runs the repository's `promtool` against the generated rules at that interval.

## Source mapping

| Model | Source |
| --- | --- |
| Eligible evaluation | [`nodeTextfileError` and `nodeReachable`](../../../../../mixins/targets.libsonnet) require the error metric to equal 1 and a reachable scrape target with the same `job`, `instance`, and `cluster` labels. |
| Six eligible evaluations | [`NodeTextFileCollectorScrapeError`](../../../../../mixins/alerts.libsonnet) uses a five-minute delay and a one-minute rule interval. |
| | The first evaluation starts the timer at minute zero. |
| Clear or reset | [Prometheus rule tests](../../../../../tests/prometheus/rules.libsonnet) check whether the alert fires when a collector recovers or an exporter is unreachable. |
| | The replay reads the `ALERTS` series after each evaluation. |

The [model](../../assets/node-textfile/NodeTextfile.tla) compares a saturating counter to a window of the six most recent eligibility values.
TLC checks every reachable combination of counter and window for unbounded sequences of one-minute evaluations.
The replay checks all seven-tick binary histories in two passes.
The first pass varies reachability across evaluations.
The second pass varies the collector error.
Each replay includes another reachable instance to exercise matching by instance.
Both replays use samples at each evaluation.
Scrape jitter, missing samples, and Alertmanager delivery are outside the check.

## Check a counterexample

To test the invariant in a scratch model, replace the streak reset in `Ineligible` with `streak' = streak`.
TLC finds a history where the counter reaches six despite an ineligible evaluation in the last six ticks.
To test the replay in a scratch checkout, remove the `nodeReachable` conjunct from `nodeTextfileError` in `mixins/targets.libsonnet` and run the check.
The model passes TLC.
`promtool` reports an alert firing while the exporter is unreachable.
Restore the conjunct and rerun the check.

## Regenerate the statechart

![NodeTextfile statechart](statechart.svg)

Set `STATECHART` to the path of `scripts/statechart` in pstack 0.15.48's `statechart` skill.
Set `TLA2TOOLS` to a TLC jar supported by the statechart tool.
Run these commands from the repository root.

```sh
model=.claude/skills/formal-verification/assets/node-textfile
out="$(mktemp -d)"
"$STATECHART" "$model/NodeTextfile.tla" \
  --config "$model/NodeTextfile.cfg" \
  --view .claude/skills/formal-verification/scripts/node-textfile/view.ts \
  --out "$out"
diff -u .claude/skills/formal-verification/references/node-textfile/statechart.mmd "$out/chart.mmd"
```

After a model or view change, inspect `report.md` in the output directory before copying `chart.mmd` over the [committed statechart](statechart.mmd).
Run `pnpm render:statecharts` after you update the Mermaid source.
The chart hides evaluations that stay in the same display state.
