# Role registry — which of the 51 roles is alive, and why the rest are not

> Generated against the tree and maintained by hand. `bin/check-role-triples.sh` reads the
> **Live** table below: an `agents/*.md` this file does not sanction fails the gate (AC-12).

**Liveness is P12's definition, not a file count.** A role is alive iff removing it from the active
profile turns something red — `bin/eval-role.sh --liveness` is the measurement, and the number below
is whatever that command last reported, never the number of playbooks in `references/roles/`.

Four conditions must hold together for a role to be assignable, and each has its own failure mode:

| Condition | Mechanism | Failing it means |
|---|---|---|
| Dispatchable | `agents/<slug>.md` | the role cannot carry a `subagent_type` at all |
| Attributable | a row in `references/review-types.txt` with a role column | the dispatch happened and the harness did not see it |
| Typed | a **required** field in `references/schemas/role-output.schema.json` | the dispatch can be counted, never confirmed |
| Routed | a category in `profiles/default.map` the classifier actually emits | the harness can never assign it on its own |

## Live — routed by the harness from a risk category

| Role | Category | Required verdict field | Agent | Attributable |
|---|---|---|---|---|
| `accessibility-reviewer` | `ui` | `severity_counts, wcag_aa_compliant` | yes | yes |
| `chaos-engineer` | `infra/deploy` | `resilience_verdict` | yes | yes |
| `data-schema-reviewer` | `data/schema` | `severity_counts, migration_safe` | yes | yes |
| `devops-platform` | `infra/deploy` | `ci_status` | yes | yes |
| `ip-contracts-reviewer` | `deps` | `ip_verdict` | yes | yes |
| `legal-compliance-checker` | `licence` | `release_recommendation` | yes | yes |
| `overengineering-reviewer` | `deps` | `verdict` | yes | yes |
| `performance-reviewer` | `perf` | `severity_counts` | yes | yes |
| `security-reviewer` | `security/auth, deps` | `severity_counts, secrets_audit_passed` | yes | yes |
| `test-designer` | `no-tests` | `test_design_verdict` | yes | yes |

## Dispatchable from the tier base set, not profile-routed

The four MANDATORY review roles are carried by `tier_base_roles` (`bin/delivery-lib.sh`), not by a
profile category. Mapping them would be a no-op: the category that would route them forces a tier
whose base set already contains them, and `--liveness` correctly calls such a binding **dead**.

| Role | Dispatch slug | Required verdict field |
|---|---|---|
| `integration-verifier` | `integration-verifier` | `integration_verified, orphans_found` |
| `architecture-reviewer` | `architecture-reviewer` | `architecture_verdict, review_mode` |
| `regression-guardian` | `regression-guardian` | `regressions_found` |
| `code-reviewer` | `tb-code-reviewer` | `approval_status` |

## Dispatchable slugs — the table `bin/check-role-triples.sh` reads

One row per `agents/*.md`. An agent file with no row here fails the gate: a dispatchable role nobody
can point at a reason for is how the set grows without anyone deciding it should (AC-12).

`generic` in the Role column is a deliberate, narrow exemption. A generic satisfies the ≥1
anti-collapse floor **without attributing** to any role, so by construction it carries no role column
in `review-types.txt` and has no playbook of its own. Marking it here is what keeps that from being
indistinguishable from an oversight.

| Slug | Role | Mind (source) | Why it exists |
|---|---|---|---|
| `accessibility-reviewer` | accessibility-reviewer | self-contained (agent-is-source) | routed from `ui` |
| `architecture-reviewer` | architecture-reviewer | self-contained (agent-is-source) | mandatory review role, tier base set |
| `chaos-engineer` | chaos-engineer | self-contained (agent-is-source) | routed from `infra/deploy` |
| `data-schema-reviewer` | data-schema-reviewer | self-contained (agent-is-source) | routed from `data/schema` |
| `devops-platform` | devops-platform | self-contained (agent-is-source) | routed from `infra/deploy` |
| `independent-reviewer` | generic | — | satisfies the ≥1 floor without attributing; kept for host compatibility (OQ-6) |
| `integration-verifier` | integration-verifier | self-contained (agent-is-source) | mandatory review role, tier base set |
| `ip-contracts-reviewer` | ip-contracts-reviewer | self-contained (agent-is-source) | routed from `deps` |
| `legal-compliance-checker` | legal-compliance-checker | self-contained (agent-is-source) | routed from `licence` |
| `overengineering-reviewer` | overengineering-reviewer | self-contained (agent-is-source) | routed from `deps` |
| `performance-reviewer` | performance-reviewer | self-contained (agent-is-source) | routed from `perf` |
| `regression-guardian` | regression-guardian | self-contained (agent-is-source) | mandatory review role, tier base set |
| `security-reviewer` | security-reviewer | self-contained (agent-is-source) | routed from `security/auth`, `deps` |
| `tb-code-reviewer` | code-reviewer | self-contained (agent-is-source) | mandatory review role; the slug is `tb-` prefixed so it stays attributable even when the `team-bootstrap:` prefix is stripped |
| `test-designer` | test-designer | self-contained (agent-is-source) | routed from `no-tests` |

`independent-reviewer` is kept deliberately (OQ-6): removing it breaks compatibility with external hosts
whose own review slugs resolve through it.

## Delivery agents (agent-is-source, Waves B–D)

Non-review roles (builders / architects / product / delivery / GTM / UX) that ship as self-contained
in-repo `team-bootstrap:<slug>` agents, sanctioned in [delivery-types.txt](delivery-types.txt) (NOT
review-types.txt — the anti-builder file-separation). They run **inline by default** (#144); dispatched
as a subagent only for a large, separable batch. Each is Typed by its `role-output.schema.json` `$def`.

| Slug | Role | Mind (source) | Why it exists |
|---|---|---|---|
| `backend-engineer` | backend-engineer | self-contained (agent-is-source) | delivery agent (builder); implements backend behavior TDD red→green |
| `frontend-engineer` | frontend-engineer | self-contained (agent-is-source) | delivery agent (builder); implements UI behavior against accepted contracts |
| `solution-architect` | solution-architect | self-contained (agent-is-source) | delivery agent; designs the solution architecture + ADR-worthy decisions |
| `cto-tech-lead` | cto-tech-lead | self-contained (agent-is-source) | delivery agent; technical leadership, tech strategy + cross-cutting decisions |
| `ai-engineer` | ai-engineer | self-contained (agent-is-source) | delivery agent (builder); LLM/AI feature implementation |
| `qa-test-engineer` | qa-test-engineer | self-contained (agent-is-source) | delivery agent; test strategy + coverage against acceptance criteria |
| `product-manager` | product-manager | self-contained (agent-is-source) | delivery agent; product framing, scope + priorities |
| `business-analyst` | business-analyst | self-contained (agent-is-source) | delivery agent; requirements analysis + acceptance criteria |
| `delivery-manager` | delivery-manager | self-contained (agent-is-source) | delivery agent; batch sequencing, risk + delivery coordination |
| `release-manager` | release-manager | self-contained (agent-is-source) | delivery agent; the release_decision gate (go/hold) |
| `discovery-research` | discovery-research | self-contained (agent-is-source) | delivery agent; best-practices briefs (web-grounded) |
| `documentation-agent` | documentation-agent | self-contained (agent-is-source) | delivery agent; docs/ADRs against the shipped change |
| `growth-marketer` | growth-marketer | self-contained (agent-is-source) | delivery agent; growth experiments + acquisition/retention |
| `product-marketer` | product-marketer | self-contained (agent-is-source) | delivery agent; positioning, messaging, launch narrative |
| `community-manager` | community-manager | self-contained (agent-is-source) | delivery agent; community engagement + moderation |
| `customer-success-manager` | customer-success-manager | self-contained (agent-is-source) | delivery agent; onboarding, retention, expansion |
| `partnerships-lead` | partnerships-lead | self-contained (agent-is-source) | delivery agent; partnership strategy + deals |
| `stakeholder-communicator` | stakeholder-communicator | self-contained (agent-is-source) | delivery agent; stakeholder updates + comms (read-only) |
| `ui-designer` | ui-designer | self-contained (agent-is-source) | delivery agent; UI design + component specs |
| `ux-designer` | ux-designer | self-contained (agent-is-source) | delivery agent; UX flows + interaction design |
| `ux-researcher` | ux-researcher | self-contained (agent-is-source) | delivery agent; user research + synthesis (read-only) |
| `whimsy-injector` | whimsy-injector | self-contained (agent-is-source) | delivery agent; delight + microcopy polish |

## Not revived — and the reason, per role

| Role | Typed? | Reason |
|---|---|---|
| `ai-engineer` | no | builder — its work is done better by `/build`, `/test` and skills than by a playbook (Д2 §1.2). A builder must never map to a review slug: that is the load-bearing anti-builder guarantee of review-types.txt. |
| `backend-engineer` | no | builder — its work is done better by `/build`, `/test` and skills than by a playbook (Д2 §1.2). A builder must never map to a review slug: that is the load-bearing anti-builder guarantee of review-types.txt. |
| `business-analyst` | no | orchestration/authoring role, not a reviewer — it produces the artefacts a batch is built from. |
| `cartographer` | no | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `community-manager` | no | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `cto-architect` | no | orchestration/authoring role, not a reviewer — it produces the artefacts a batch is built from. |
| `cto-tech-lead` | no | orchestration/authoring role, not a reviewer — it produces the artefacts a batch is built from. |
| `culture-team-dd` | yes | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `customer-health-analyst` | yes | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `customer-success-manager` | no | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `delivery-manager` | no | orchestration/authoring role, not a reviewer — it produces the artefacts a batch is built from. |
| `discovery-research` | no | orchestration/authoring role, not a reviewer — it produces the artefacts a batch is built from. |
| `documentation-agent` | no | orchestration/authoring role, not a reviewer — it produces the artefacts a batch is built from. |
| `financial-analyst` | yes | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `frontend-engineer` | yes | builder — its work is done better by `/build`, `/test` and skills than by a playbook (Д2 §1.2). A builder must never map to a review slug: that is the load-bearing anti-builder guarantee of review-types.txt. |
| `funnel-auditor` | no | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `gap-backlog-author` | yes | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `gatekeeper` | no | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `growth-marketer` | no | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `incident-responder` | yes | belongs to the `incident` pipeline, not to a code batch. |
| `investment-thesis-author` | yes | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `market-analyst` | yes | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `partnerships-lead` | no | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `product-ba` | no | orchestration/authoring role, not a reviewer — it produces the artefacts a batch is built from. |
| `product-manager` | no | orchestration/authoring role, not a reviewer — it produces the artefacts a batch is built from. |
| `product-marketer` | no | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `qa-test-engineer` | yes | pipeline role; the review-side question it would ask is `test-designer`'s. |
| `recon` | yes | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `release-docs` | yes | orchestration/authoring role, not a reviewer — it produces the artefacts a batch is built from. |
| `release-manager` | yes | closure role, dispatched by the pipeline rather than by a risk category. |
| `solution-architect` | no | orchestration/authoring role, not a reviewer — it produces the artefacts a batch is built from. |
| `stakeholder-communicator` | no | orchestration/authoring role, not a reviewer — it produces the artefacts a batch is built from. |
| `ui-designer` | no | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `usecase-miner` | no | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `ux-designer` | no | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |
| `ux-researcher` | no | orchestration/authoring role, not a reviewer — it produces the artefacts a batch is built from. |
| `whimsy-injector` | no | business tail — belongs to the `audit-dd` / `l2p` pipelines, a separate product track (Д2 §1.2). Not a code-batch review role. |

## Deliberately unmapped categories

- **`api/contract`** — its natural owner is `integration-verifier`, but the category forces the
  `full` tier, whose base set already contains that role. This is the AC-15 answer, verified rather
  than assumed: adding `api/contract  integration-verifier` to `profiles/default.map` and running
  `bin/eval-role.sh --liveness` reports the binding **DEAD**, because removing it changes no outcome.
  A no-op entry inflates the appearance of routing without adding any, and P12 exists to refuse
  exactly that. It stays unmapped until either the role leaves the `full` base set or a narrower
  contract-risk category exists that does not force `full`. Already in the tier base set for the tier its category forces, so a profile entry could never change an outcome — `--liveness` reports such a binding dead.

## Deferred — playbook volume

`references/roles/` is **6992 lines**. Milestone 020 (AC-31) asked for a 30 % reduction and delivered
**2.9 %**, and the shortfall is recorded here rather than closed by redefining the target.

What was compressed, and why only that: the four builder playbooks, 522 → 309 lines (−41 % on the
set). Their bulk was a filled-in copy of the handoff template — a prose restatement of
`role-output.schema.json`, which is machine-validated, so deleting it removes a duplicate rather than
knowledge — and the edit→verify→repair cycle, which `/build` and `/test` run. The two acceptance
criteria neither tool carries stayed: bounded retry at three cycles per check, and never
`status: completed` over a failing check.

Why the number could not be reached from that scope. The builder set is 7 % of the directory. The
bulk is the business tail — `community-manager` 363, `partnerships-lead` 339,
`customer-success-manager` 323, `ui-designer` 256, `growth-marketer` 255, `product-marketer` 237 —
which the milestone's own **Out of scope** section assigns to the `audit-dd` / `l2p` track. Deleting
the entire builder set would still have yielded 7 %.

**The rule that actually governs this, and it is stricter than the number:** a playbook is compressed
only after its knowledge is provably in an eval that reddens when it is removed (constitution **P12**,
and R6 of the milestone). `bin/eval-role.sh --liveness` reports 11 live bindings; the business-tail
roles have none, so compressing them now would delete knowledge recorded nowhere else. The 30 % was
an estimate made before that rule existed.

**Reopen when** the business tail gets routing signals and reddening evals of its own — the `audit-dd`
and `l2p` pipelines are where that work belongs. At that point the volume follows for the same reason
the builder set's did, and the number stops being the thing anyone has to argue about.

## Cost

Fan-out is bounded by what the diff trips, not by the size of this table: a batch earns the tier base
set plus the roles its own categories add. The widest realistic code batch today (a dependency bump
that also touches infra) reaches eight roles. `bin/delivery-metrics.sh` publishes the share of batches
whose assigned set differs from the tier default — a value near zero means the selector does not
discriminate and this table is decoration (ADR-0016, OQ-3).

## Roles led by a third-party method (ADR-0026)

The role keeps its identity, contract, rules and gates; the method is a skill shipped in `skills/` (an embedded
agent text for `cto-architect` and `test-designer`), pinned and checked by `bin/check-third-party.sh`. `discovery-research` is led by the host's `deep-research` skill with a stated
WebSearch fallback, so it has no embedded text.

| Role | Method | Source | Licence |
|---|---|---|---|
| `product-marketer` | `copywriting` | coreyhaines31/marketingskills @ `2bf95edb4ebd` | MIT |
| `product-marketer` | `product-marketing` | coreyhaines31/marketingskills @ `2bf95edb4ebd` | MIT |
| `funnel-auditor` | `cro` | coreyhaines31/marketingskills @ `2bf95edb4ebd` | MIT |
| `growth-marketer` | `customer-research` | coreyhaines31/marketingskills @ `2bf95edb4ebd` | MIT |
| `market-analyst` | `competitor-profiling` | coreyhaines31/marketingskills @ `2bf95edb4ebd` | MIT |
| `community-manager` | `community-marketing` | coreyhaines31/marketingskills @ `2bf95edb4ebd` | MIT |
| `customer-success-manager` | `churn-prevention` | coreyhaines31/marketingskills @ `2bf95edb4ebd` | MIT |
| `product-manager` | `write-spec` | anthropics/knowledge-work-plugins @ `5e504ae11498` | Apache-2.0 |
| `ux-researcher` | `synthesize-research` | anthropics/knowledge-work-plugins @ `5e504ae11498` | Apache-2.0 |
| `stakeholder-communicator` | `stakeholder-update` | anthropics/knowledge-work-plugins @ `5e504ae11498` | Apache-2.0 |
| `incident-responder` | `incident-response` | anthropics/knowledge-work-plugins @ `5e504ae11498` | Apache-2.0 |
| `customer-health-analyst` | `customer-health` | anthropics/knowledge-work-plugins @ `5e504ae11498` | Apache-2.0 |
| `ui-designer` | `frontend-design` | anthropics/claude-plugins-official @ `0fbfda5a91f4` | Apache-2.0 |
| `frontend-engineer` | `frontend-design` | anthropics/claude-plugins-official @ `0fbfda5a91f4` | Apache-2.0 |
| `financial-analyst` | `unit-economics` | anthropics/financial-services @ `3e32c2287dcb` | Apache-2.0 |
| `cto-architect` | `code-architect` | anthropics/claude-plugins-official @ `0fbfda5a91f4` | Apache-2.0 |
| `test-designer` | `pr-test-analyzer` | anthropics/claude-plugins-official @ `0fbfda5a91f4` | Apache-2.0 |
