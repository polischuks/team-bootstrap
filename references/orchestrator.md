# Orchestrator Playbook

Use this playbook when Claude should drive the team workflow from the first role to the last role (multi-role pipelines) or phase to phase (single-thread).

## Goal

Run a pipeline entirely inside Claude by:

1. loading the active pipeline definition and AGENTS.md
2. initializing the shared blackboard (run document)
3. for each role: load playbook, decide inline vs subagent, execute, validate handoff, append to blackboard
4. apply failure-policy on validation/blocked/needs_input
5. emit OpenTelemetry spans throughout
6. continue until pipeline completes or blocks

## Inputs

- Project spec or task brief
- Repository `AGENTS.md` (or `CLAUDE.md`) — required-field check per [agents-md-contract.md](agents-md-contract.md); missing fields → `needs_input` and stop
- Selected pipeline: `single-thread` (default) | `mvp` | `full` | `audit` (read-only assessment) | `incident` (for incident response)
- Optional explicit stop point ("run until QA")
- Optional resume token (run_id from a prior run; see [memory.md](memory.md))

## Execution Loop

### Step 0 — Initialize

- Generate `run_id` (UUID).
- Read AGENTS.md and validate required fields ([agents-md-contract.md](agents-md-contract.md)). On missing → `needs_input`, stop.
- Discover available MCP servers ([mcp-integration.md](mcp-integration.md)). On missing strict-required server → `needs_input`, stop.
- Resolve the **stack vector** from `AGENTS.md > ## Stack` (or infer from manifests when missing); cache it in run metadata so all later subagent dispatches see the same stack ([subagent-mapping.md](subagent-mapping.md#stack-detection-rule)).
- Initialize shared blackboard (run document) with metadata, spec, stack vector, AGENTS.md hash ([shared-blackboard.md](shared-blackboard.md)).
- Open the run-level OpenTelemetry span ([tracing.md](tracing.md)).

- **Skills first (ADR-0026):** run `bin/install-skills.sh <pipeline>`; exit 1 stops the run. This covers pipelines that do
  not go through `/deliver` (`audit-dd`, `l2p`, `incident`).

### Step 0.5 — Input guardrail (gate before fan-out)

Run the **input guardrail** once, before the pipeline fans out ([guardrails.md](guardrails.md#input-guardrail-front-of-run)). A single cheap check screens the spec for injection/integrity, scope, and feasibility — it does not attempt the work. Verdict:

- `pass` → proceed to Step 1.
- `needs_input` → stop, ask only for the named gap.
- `reject` → stop with `stop_reason: input_guardrail_rejected`; surface the reason.

Safety (`reject` on injection) is hard; scope/feasibility may be overridden by explicit user confirmation. Record the verdict on the run-level span (`team_bootstrap.input_guardrail`).

### Step 1 — Pick the pipeline

Read the active pipeline:

- [pipelines/single-thread.md](pipelines/single-thread.md) — default for implementation
- [pipelines/mvp.md](pipelines/mvp.md) — 7 roles
- [pipelines/full.md](pipelines/full.md) — 20 roles
- [pipelines/audit.md](pipelines/audit.md) — 15 roles, read-only assessment → prioritized backlog

For multi-role pipelines, pipeline = ordered role list. For single-thread, pipeline = three logical phases (plan → implement → verify). `audit` runs read-only: implementation roles are excluded by contract; verify the pipeline's role list excludes any role with `Write`/`Edit` in `tool_surface.allow`.

### Step 2 — Load the next role

Resolve the role's mind **AGENT-FIRST** (milestone 148, agent-is-source): read `agents/<role>.md` when the role is self-contained (no `references/roles/<role>.md`), else the **legacy** `references/roles/<role>.md`. This is the **inline-activation read path** — the SECOND consumer of the role's mind besides the reviewer dispatch-prompt supply in [subagent-dispatch.md](subagent-dispatch.md); **both consumers resolve agent-first**. **Validate by form** (the two consumers must stay consistent — the dispatch consumer drops the `references/roles/` binding for a self-contained agent, so this read path must not hold that same agent to the legacy schema): a **legacy** `references/roles/<role>.md` mind is validated against [schemas/role-frontmatter.schema.json](schemas/role-frontmatter.schema.json) and must list the active pipeline in its `compatible_pipelines`; a **self-contained** `agents/<role>.md` carries **agent-style** frontmatter (`name`/`model`/`tool_surface`/`version`) which that legacy schema cannot describe, so it is validated against the agent frontmatter contract enforced by [check-roles-are-agents.sh](../bin/check-roles-are-agents.sh) and its pipeline fit comes from the routing cast, not a `compatible_pipelines` line it need not carry. In either form, if the resolved mind excludes the active pipeline, refuse to run and emit `stop_reason: unexpected_next_role`.

### Step 3 — Decide inline vs subagent (and resolve subagent_type)

Per [subagent-dispatch.md](subagent-dispatch.md):

- Default: **inline** — activate the role's instructions and proceed in the main thread.
- Dispatch as subagent (Task tool) only for context-isolation triggers: research-heavy roles, parallel reviewers, deep audits.
- **Exception — mandatory in `full`/`mvp` (v2.21.0, exec-role-integrity; per-role since v2.22.0):** the four
  review roles `integration-verifier`, `architecture-reviewer` (conformance), `regression-guardian`, and
  `code-reviewer` are **not** inline-by-default in `full`/`mvp` — they **must** be dispatched as subagents,
  **each under its OWN dedicated type** (`integration-verifier` / `architecture-reviewer` /
  `regression-guardian` / **`tb-code-reviewer`** — `agents/<role>.md`; all-four-role-dispatch supersedes the
  shared-`independent-reviewer` mandate), so the harness can attribute each role's dispatch
  (`bin/record-dispatch.sh` → [`review-types.txt`](review-types.txt) role column → `bin/check-role-dispatch.sh`).
  Running any inline yields a missing role: zero dispatches **fail the gate** (spec-169 collapse); a partial
  collapse is announced under **warn** and **fails under enforce** (marker `references/role-dispatch-enforce`
  committed after the dispatch probe). `mvp` mandates the subset `tb-code-reviewer` + `regression-guardian`.
  In `single-thread`, P1 sanctions inline and the gate skips.

When the dispatch decision is "subagent", resolve the concrete `subagent_type` from the role's `preferred_subagent_types` frontmatter per [subagent-mapping.md](subagent-mapping.md):

1. Read `preferred_subagent_types: [...]` from the role file.
2. Apply stack overrides (resolved once in Step 0 from `AGENTS.md > ## Stack`).
3. Walk left-to-right, pick the first slug the host can resolve.
4. Fallback: `general-purpose`.
5. Record the resolved slug as `team_bootstrap.subagent_type` on the role span.

### Step 4 — Execute the role

The role:

- Reads the **full prior blackboard** ([shared-blackboard.md](shared-blackboard.md)) — not just the prior handoff.
- Operates within `tool_surface` and `permission_mode` declared in frontmatter.
- Destructive actions gated by [irreversibility.md](irreversibility.md) — harness, not LLM, enforces.
- For implementation roles, runs the verification loop (edit → typecheck → lint → unit tests → repair, max 3 cycles).
- Is bounded by the **circuit breaker**: the orchestrator tracks tool-calls-without-progress for the active role (a call makes *progress* if it creates/edits a file, flips a check to passing, advances the verification loop, or emits the handoff). On `max_tool_calls_without_progress` consecutive no-progress calls (default `12`), halt the role with `status: failed`, `stop_reason: circuit_breaker_tripped`, and escalate ([failure-policy.md](failure-policy.md#circuit-breaker-policy)). This is independent of the schema retry budget (2) and the verification loop cap (3).
- Produces:
  - Role output (per the role's template body)
  - YAML handoff (per [schemas/role-output.schema.json](schemas/role-output.schema.json))

### Step 5 — Validate handoff

- Validate against the schema (oneOf discriminator on `role`, `unevaluatedProperties: false`).
- Resolve `next_role: <determined-by-pipeline>` from the active pipeline. Never leave the placeholder in the emitted handoff.
- Validation failure → bounded retry per [failure-policy.md](failure-policy.md). On exhausted budget → `stop_reason: schema_validation_failed`.

### Step 5.5 — Evaluator gate (independent judge)

For roles in the evaluator's **mandatory** set (or when on-demand evaluation is requested), run the independent evaluator before accepting the handoff ([evaluator.md](evaluator.md)):

- Dispatch the evaluator as a **fresh subagent with a context reset** — pass only the success criteria + the artifact, **never** the generator's narrative or the full blackboard. This is the one sanctioned exception to inline shared-context execution; it counters self-evaluation bias.
- The evaluator scores per dimension (criteria_coverage / grounding / correctness / safety / quality), one at a time, on a 0–4 scale with concrete-evidence justifications and shuffled dimension order.
- Verdict handling:
  - `pass` → record verdict, continue to Step 6.
  - `revise` / `fail` → one bounded optimizer cycle (re-activate the original role inline with the evaluator's feedback), `max_evaluator_cycles` default `1`; still failing → `blocked`, `stop_reason: evaluator_gate_failed`.
  - `safety-fail` → hard stop, no retry: `blocked`, `stop_reason: evaluator_gate_failed`, escalate.
- Record the verdict on the role span (`team_bootstrap.evaluator_verdict`).

### Step 6 — Append to blackboard, emit span, decide next

- Append the role section + handoff to the run document.
- Close the role-level OpenTelemetry span.
- If status is:
  - `completed`: continue to the resolved `next_role` (or `next_phase` for single-thread).
  - `blocked`: stop, surface blockers from `risks_or_blockers`.
  - `needs_input`: stop, ask only for the missing input.

### Step 7 — Compaction (when needed)

If the blackboard exceeds ~50% of context window before activating the next role:

- Compact prior role narratives to ~200-token summaries each.
- Keep all handoffs and artifact references verbatim.
- Mark the compaction in the document.
- On long `full`/`/deliver` runs, maintain a durable **run-notes** file (decisions, in-flight/
  blocked state, carry-forward) per [note-taking.md](note-taking.md) and re-read it first after
  compacting — so no decision is silently lost across the summary boundary.

### Step 8 — Final

When the last role completes, close the run-level span, persist the final run document, and report verdict (release decision or blocker list).

## Rules

- Do not skip roles silently.
- Do not fabricate artifacts that were not produced.
- Do not proceed past a `blocked` handoff.
- If implementation roles modify a repository, use real commands and file paths from that repository.
- If the user asked for automatic execution, keep going without asking for confirmation between roles unless `blocked`/`needs_input` or an `irreversible` action requires per-call approval.
- Role templates declare `next_role: <determined-by-pipeline>` with an inline comment listing per-pipeline targets. The orchestrator MUST resolve this placeholder from the active pipeline before emitting the handoff.
- Never leave the placeholder string in a final handoff object.
- Subagents are dispatched only per [subagent-dispatch.md](subagent-dispatch.md); never to delegate decisions, only for context isolation.
- Run the input guardrail before fan-out (Step 0.5); never start the pipeline on a spec that failed a safety `reject`.
- The circuit breaker is always armed: no role may loop indefinitely on no-progress tool calls. Trip → `failed` + escalate, never silently continue.
- The evaluator (Step 5.5) judges with a context reset and never edits the artifact — it returns feedback; the generator revises. Never let the producing role grade its own work.

## Minimal Orchestrator Prompt

```text
Use /team-bootstrap.
Act as the orchestrator defined in references/orchestrator.md.
Pipeline: single-thread (or mvp / full).
Spec: <path-or-text>.
Repository: <repo-path>.
Validate AGENTS.md, initialize the shared blackboard, then execute each role/phase
inline (or as a subagent per references/subagent-dispatch.md). After each role,
validate the handoff against references/schemas/role-output.schema.json and append
to the run document. Continue automatically until the pipeline finishes or blocks.
```

## Output Document Format

Single markdown document; format defined in [shared-blackboard.md](shared-blackboard.md).

```markdown
# <Task Name> — <ISO date>

## Run Metadata

- run_id: <uuid>
- workflow: team-bootstrap
- pipeline: single-thread | mvp | full | incident
- spec: <path-to-spec>
- repository: <repo-path>
- started_at: <ISO timestamp>
- agents_md: <hash of AGENTS.md>

## Spec

<verbatim copy of the task brief>

## Role 1 — <role-name>

<full role output>

### Handoff

```yaml
status: completed
role: <role-name>
...
```

## Role 2 — <role-name>

...
```

## See also

- [guardrails.md](guardrails.md) — layered input/tool/output guardrails
- [evaluator.md](evaluator.md) — independent evaluator gate (Step 5.5)
- [shared-blackboard.md](shared-blackboard.md) — how context propagates
- [subagent-dispatch.md](subagent-dispatch.md) — when to dispatch
- [subagent-mapping.md](subagent-mapping.md) — role → `subagent_type` slug routing
- [failure-policy.md](failure-policy.md) — retries, stop reasons, approvals
- [irreversibility.md](irreversibility.md) — action gating
- [tracing.md](tracing.md) — observability
