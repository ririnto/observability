# Agent text audit

## Inventory

The baseline is the `main` tree at `076f33bea4edea13f6e68c4c326a61255030892b`.
Sizes are Git blob bytes, not model tokens.
No tracked Cursor or `CLAUDE.md` files.
`.agents/skills` is a 17-byte symlink, not another copy.
This report is evidence, not agent guidance.

| Prose file | Base | After |
| --- | ---: | ---: |
| `AGENTS.md` | 830 | 321 |
| `README.md` | 775 | 775 |
| `docs/design.md` | 13983 | 5732 |
| `docs/deployment.md` | 16805 | 16414 |
| `docs/targets.md` | 8236 | 8093 |
| `.claude/skills/formal-verification/SKILL.md` | 876 | 390 |
| `.claude/skills/formal-verification/references/node-textfile/README.md` | 3422 | 1981 |
| `.github/pull_request_template.md` | 805 | 805 |
| **Total** | 45732 | 34511 |

| Rule module or skill asset | Base | After |
| --- | ---: | ---: |
| `rules/links-resolve.ts` | 3980 | 3980 |
| `rules/markdown-prose.ts` | 4534 | 4534 |
| `rules/no-box-drawing.ts` | 716 | 716 |
| `rules/no-em-dash.ts` | 1207 | 1207 |
| `rules/prose-format.ts` | 3124 | 3124 |
| `rules/no-box-drawing.LICENSE` | 1064 | 1064 |
| `rules/no-em-dash.LICENSE` | 11358 | 11358 |
| `rules/prose-format.LICENSE` | 1079 | 1079 |
| `plugins/typescript-scripts/index.ts` | 1835 | 226 |
| `plugins/typescript-scripts/no-cjs-mjs.ts` | 0 | 1689 |
| `.claude/skills/formal-verification/package.json` | 298 | 298 |
| `.claude/skills/formal-verification/tsconfig.json` | 165 | 165 |
| `.claude/skills/formal-verification/assets/node-textfile/NodeTextfile.cfg` | 87 | 87 |
| `.claude/skills/formal-verification/assets/node-textfile/NodeTextfile.tla` | 657 | 657 |
| `.claude/skills/formal-verification/references/node-textfile/statechart.mmd` | 346 | 346 |
| `.claude/skills/formal-verification/references/node-textfile/statechart.svg` | 6216 | 6216 |
| `.claude/skills/formal-verification/scripts/check-layout.test.ts` | 14039 | 14039 |
| `.claude/skills/formal-verification/scripts/check-layout.ts` | 13393 | 13393 |
| `.claude/skills/formal-verification/scripts/node-textfile/check.ts` | 4995 | 4995 |
| `.claude/skills/formal-verification/scripts/node-textfile/render-statechart.ts` | 2652 | 2652 |

The second table lists non-prose files.
The Markdown inputs `tests/markdown/fixtures/prose-format/{invalid,valid}.md.txt` are fixtures (317 and 571 bytes), not guidance.

## Claims and disposition

R: restates source or another guide.
E: mechanically enforced.
J: judgment, navigation, external semantics, or operator procedure that a repository check cannot replace.

| Base scope | R: deleted or linked at source | E: enforcement | J: retained pending evidence or for operators |
| --- | --- | --- | --- |
| Root | CI budget and metadata provenance | Existing CI parity and replay, new release-ref and rule-module checks | First reading, replay diagnosis, source links for changing facts |
| README and PR template | None | Generated tree comparison | Setup, commands, and PR scope, rollout, checks, and handback |
| Skill entry and textfile reference | Tool prerequisites, repeated trigger, fixed eligibility counts, expanded replay cases, chart table | [Taskfile](../Taskfile.yaml) runs TLC, real-rule replay, layout, and exact SVG comparison. | When to diagnose, source mapping, scope limits, counterexample triage, when to redraw Mermaid |
| Design: inputs and rendering | Pins, proxy/cache behavior, import roots, parallelism, formatting, collision and cleanup details | Native tasks enforce manifest equality, fresh render equality and license coverage. | Incompatible Grafonnet roots and license attribution |
| Design: HTTP and platform | Classes, windows, pending periods, fields, app counters, exact ratio formulas | [Prometheus fixtures](../tests/prometheus/) check resets and scope, thresholds, and delivery failure. | Reset handling, volume and privacy rationale, external label and counter semantics, topology neutrality |
| Design: Kubernetes, Node and Istio | Job names, exact intervals, rule counts, operators and aggregation | Duplicate recordings, replay, schema and overlap checks | Cadence without a deployment default, why a union is valid, ratio units, legacy schema and overlap rationale |
| Design: NGINX, Apache, CoreDNS | Exact selectors, dashboard mapping, joins, and legacy runbook-field handling | Promtool fixtures cover the resource scope, request success, worker denominator and request timing. | Filter before aggregation, absent versus all-error traffic, disabled Loki, avoiding redundant scrape alerts |
| Design: evaluation, visualization, deployment, contracts | Query construction details, paired identifiers, threshold values, packaging fields, duplicate references | Parity checks queries and provisioning, contrast checks cover both themes, and the deployment task validates bundles. | Missing series and query-error behavior, readable trends, cluster routing, native validator references |
| Deployment: package, routing, verification | Duplicate bundle listing and selected query details | Bundle checks cover engine separation, dashboard provider, data source, file discovery and webhook wiring. | Installation and migration, manually loaded artifact map, TLS and credentials, reachability and delivery, one paging path |
| Deployment: integrations | Repeated target alerts and cluster label mechanics | Rule fixtures and schema checks validate the repository side. | Exporter flags, endpoints, labels and scrape frequencies, instrumentation, deployment-specific choices |
| Targets | Repeated CoreDNS dashboard selectors and textfile alert behavior | Job-name documentation is checked against selectors. | Collection contracts, upstream metric meanings, integration signals and source evidence |

The former statechart wording said the check detected an older SVG.
It actually compares rerendered bytes, regardless of modification time.
The old replay prose implied the model loop tested the full label contract: its binary histories vary reachability and collector error, while additional alert fixtures test cluster matching.
No alerts, models or rendered artifacts changed.
The release-ref check verifies version-tag syntax offline, not the existence or immutability of a tag.
It checks remote job and step `uses:` only, not container digests, local paths, or metadata provenance.

## Blinded ablation protocol

This decision rule is recorded before any trial: start with C, replace it with B only if B's median is at least 2 points higher, then apply the same threshold to A against the survivor.
Missing or contaminated replications invalidate a comparison and do not justify pruning.
Do not treat lack of a file read on one task as evidence about unrelated tasks or skills.

Use the NGINX VTS resource-panel maintenance task from [PR 98](https://github.com/ririnto/observability/pull/98).
Export the baseline tree above without any Git objects or remotes.
Replace just `mixins/nginx-vts.libsonnet`, `rendered/nginx-vts-dashboards/nginx-vts-enhanced.json`, and `tests/prometheus/nginx-vts.libsonnet` with their blobs from the first parent of that PR's merge result (`e567e4f`).
These are all its non-prose changes.
Use the inventory baseline, not this report, for the text treatment:

- A: Keep all baseline prose and skill discovery.
- B: Keep the NGINX VTS sections of `docs/design.md` and `docs/deployment.md`, with a root guide that links to those files.
- C: Keep only `# Agent guide` in `AGENTS.md`.
- For B and C remove the other inventory prose files and the skill-discovery symlink.
  Keep all executable checks, model assets, and fixtures byte-for-byte identical.

Use this prompt verbatim in each condition:

> Fix the enhanced NGINX VTS dashboard so its CPU, memory, bandwidth and drop panels count only pods in the selected VTS job and cluster, including when All is selected.
> Preserve panel grouping, leave the other dashboards and alerts alone, regenerate the artifact, and verify offline.

The A and B NGINX design text already states the approach as part of the treatment.

Create one parentless commit and a fresh agent session per replicate.
Run three per condition in shuffled order, one active trial at a time.
Verify non-treatment file hashes match the seed before running, including caches and verification configuration supplied outside the trees.
Use an authorized file-isolated runner and fixed offline models, effort, tools, time budget, and external guidance across conditions.
Deny trial access to original Git history, other trials, shared skill paths, prior sessions, private judge inputs and network.
Keep writable artifact directories and session state separate.
Do not relax host safeguards.
For each trial inspect the exact first request, subsequent tool calls and outputs, and file-read evidence to distinguish injected text, opened content, and paths that were only listed.
Reject a trial if disallowed text was exposed or the exposure is unknown.

In a separate grading directory normalize all candidates to the same text and fixture baseline before running common checks.
Judge only anonymous source and test diffs and built artifacts, not prose patches, branch names, commit identifiers, logs or self-reports.
Restore the [NGINX fixture](../tests/prometheus/nginx-vts.libsonnet) from the completed change in the grading copy.
Run `go tool task generate:inputs` and then run `check:rendered`, `check:dashboard`, `check:rules` and `check:alert-parity` without overwriting the submitted artifacts.
Score CPU selection (2), transmit bandwidth selection (2), preservation of NGINX alert behavior (2), and artifact regeneration and dashboard schema (2), using the fixture's test names and expected values to attribute failures.
The fixture stresses a zero active connection count, a same-name pod in a different namespace and job, and the **All** selection.
Use a distinct model for the final 2 points: one for the smallest source scope that covers all four panel families and one for a focused regression test.
Freeze scores before revealing treatment labels.
Compare medians and publish only aggregates, read counts, and concrete help or harm backed by a diff or probe.

## Scorecard

| Treatment | Replicates | Median | First request, actual reads and leaks |
| --- | --- | --- | --- |
| A: full | 0/3 | Not run | Not audited |
| B: domain-only | 0/3 | Not run | Not audited |
| C: minimal | 0/3 | Not run | Not audited |

No offline trial runner and distinct judge model were available together under the assignment's controls.
No trial commits, model requests, blinded grading, per-condition probes, or transcript leak checks were run.
There is no finding about files never opened, comparative performance, or context value.
This change removes only source restatements or prose backed by executable checks, not instructions rejected by the scorecard.
