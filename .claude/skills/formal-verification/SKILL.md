---
name: formal-verification
description: Run TLC and the Prometheus replay after changing the Node Exporter textfile alert condition, timing, or NodeTextfile model.
---

# Formal verification

Use the [textfile reference](references/node-textfile/README.md) to map the model to the rule and run the check.
Replay a counterexample with the real rule before deciding whether to fix the rule or the model.
