---
name: formal-verification
description: Verify the Node Exporter textfile alert with a TLA+ model and a promtool replay after a change to its condition or timing. Use when editing NodeTextFileCollectorScrapeError, nodeTextfileError, the textfile alert `for` timing, or the NodeTextfile model.
compatibility: Requires Java for the TLC model check, plus the Node.js, pnpm, and Go toolchain that the repository pins.
---

# Formal verification

Run the [Node Exporter textfile check](references/node-textfile/README.md#run-the-check) after changing `NodeTextFileCollectorScrapeError` in `mixins/alerts.libsonnet` or the expressions it reads in `mixins/targets.libsonnet`.
Read the [source mapping](references/node-textfile/README.md#source-mapping) before editing the model, and replay a counterexample with the real rule before deciding whether to fix the rule or the model.
