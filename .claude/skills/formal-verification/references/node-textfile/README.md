# Node Exporter textfile alert

`NodeTextFileCollectorScrapeError` fires when Prometheus observes a reachable Node Exporter with a textfile collector error from the first qualifying evaluation through five elapsed minutes.
An ineligible evaluation clears a firing alert and resets a pending alert.
A firing alert during a scrape outage can send the operator to investigate the collector instead of the failed scrape.

## Run the check

Run this command from the repository root to use the TLC jar bundled with `tla-chaos-loop`.

```sh
go tool task check:node-textfile
```

Set `TLA2TOOLS` to an alternate jar path to override the bundled jar.

## Source mapping

| Model | Source |
| --- | --- |
| Eligible evaluation | [`nodeTextfileError` and `nodeReachable`](../../../../../mixins/targets.libsonnet) require the error metric to equal 1 and a reachable scrape target with the same `job`, `instance`, and `cluster` labels. |
| Six eligible evaluations | [`NodeTextFileCollectorScrapeError`](../../../../../mixins/alerts.libsonnet) uses a five-minute delay and a one-minute rule interval. |
| | The first evaluation starts the timer at minute zero. |
| Clear or reset | [Prometheus rule tests](../../../../../tests/prometheus/rules.libsonnet) check whether the alert fires when a collector recovers or an exporter is unreachable. |

The [model](../../assets/node-textfile/NodeTextfile.tla) compares a saturating counter to a window of the six most recent eligibility values.
TLC checks every reachable combination of counter and window for unbounded sequences of one-minute evaluations.
The replay checks all seven-tick binary histories with a separate target for each history and cause.
The first pass varies reachability across evaluations.
The second pass varies the collector error.
One extra reachable instance exercises matching by instance without a collector error.
The replay also distinguishes explicit Prometheus staleness, which clears a firing alert, from one omitted sample within the lookback window, which does not.
Scrape jitter, prolonged gaps, and Alertmanager delivery are outside the check.

## Check a counterexample

To test the invariant in a scratch model, replace the streak reset in `Ineligible` with `streak' = streak`.
TLC finds a history where the counter reaches six despite an ineligible evaluation in the last six ticks.
To test the replay in a scratch checkout, remove the `nodeReachable` conjunct from `nodeTextfileError` in `mixins/targets.libsonnet` and run the check.
The model passes TLC.
`promtool` reports an alert firing while the exporter is unreachable.
Restore the conjunct and rerun the check.

## Regenerate the statechart

![NodeTextfile statechart](statechart.svg)

[statechart.mmd](statechart.mmd) is the source of the chart, and it hides evaluations that stay in the same display state.
Its states map to the model as follows.

| Display state | Model condition |
| --- | --- |
| Inactive | `streak = 0` |
| Pending | `0 < streak < SamplesToFire` |
| Firing | `streak = SamplesToFire` |
| Reset to Inactive | Any evaluation that keeps the window from six consecutive eligible samples |

Update the Mermaid source when a model or `SamplesToFire` change moves a transition, then run `go tool task render:statecharts` from the repository root to redraw the SVG with the bundled renderer.
`go tool task check:statecharts` fails when the SVG is older than the Mermaid source.
