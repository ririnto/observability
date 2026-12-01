---
name: formal-verification
description: Verify the Node Exporter textfile alert after a change to its condition or timing.
---

# Formal verification

Use the [Node Exporter textfile alert check](references/node-textfile/README.md) when you change the alert's condition or timing.
The check runs the TLA+ model and replays bounded histories against the generated Prometheus rules.

Read the source mapping and assumptions before editing the model.
Run pstack's `statechart` skill on the model to inspect any counterexample or draw the passing state graph.
Replay a counterexample with the real rule before deciding whether to fix the implementation or update the model.

The [source mapping](references/node-textfile/README.md#source-mapping) documents how the rule matches a textfile error to a reachable target by `job`, `instance`, and `cluster`.
The model takes eligibility as input and checks alert timing for one target.
The [Prometheus rule tests](../../../tests/prometheus/rules.libsonnet) cover reachability across clusters that share a job and instance.
