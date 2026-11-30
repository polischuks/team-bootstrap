# Security Policy

team-bootstrap orchestrates AI agents that can read, write, and execute against
your repositories. Security is a first-class concern of the design, not an
afterthought — see [references/irreversibility.md](references/irreversibility.md)
and [references/guardrails.md](references/guardrails.md).

## Supported versions

The latest released version receives security fixes. Older versions do not.

## Reporting a vulnerability

**Do not open a public issue for security problems.**

Use GitHub's private vulnerability reporting:
**Security → Report a vulnerability** on this repository. This opens a private
advisory visible only to the maintainer.

Please include:

- The affected file(s), role, or pipeline.
- A description of the issue and its impact (e.g. a role's `tool_surface` allowing
  an irreversible action it shouldn't, a guardrail that can be bypassed, a prompt-
  injection path that escalates tool access).
- Steps to reproduce, and a suggested fix if you have one.

You can expect an initial response within a few days. Coordinated disclosure is
appreciated: please give a reasonable window to ship a fix before public discussion.

## What this project executes

Reasoning happens inside the user's Claude Code harness, against the user's own
credentials and repository. But the plugin is **not** inert markdown: it ships
**39 scripts under `bin/`** and wires them into **12 Claude Code hook events** via
[hooks/hooks.json](hooks/hooks.json):

| Hook event | Script(s) | Effect |
| --- | --- | --- |
| `UserPromptSubmit` | `delivery-marker-init.sh` | arms/updates the run marker when the prompt **is** the delivery command (never on a mention); injects context |
| `PreToolUse[Skill]` | `delivery-marker-init.sh` | the same when the model invokes the deliver skill itself |
| `UserPromptExpansion` | `judge-tier.sh` + a `type: agent` handler | may invoke a model to size the milestone |
| `SessionStart` | `session-context.sh` | injects the constitution and invariants as context |
| `SessionStart` (async) | `install-skills.sh --session` | **network + write** — installs missing pinned skills into `~/.claude/skills` |
| `PreToolUse[Agent\|Task]` | `record-dispatch.sh` | records role dispatches; rewrites the dispatch prompt via `updatedInput` |
| `PreToolUse[Bash]` | `guard-git.sh` | **blocking** — refuses a git command, or escalates via `permissionDecision: "ask"` |
| `PostToolBatch` | `check-review-batch.sh` | **blocking** — gates a parallel reviewer fan-out |
| `PreCompact` / `PostCompact` | `session-context.sh` | preserves the blackboard across context compaction |
| `TaskCreated` / `TaskCompleted` | `record-task.sh` | records native task lifecycle events |
| `SubagentStart` | `subagent-brief.sh` | hands a review role its plan (context only; cannot block) |
| `SubagentStop` | `check-role-verdict.sh` | captures a finished review role's typed verdict; **blocking** only on a malformed verdict |
| `Stop` | `quality-gate.sh`, `delivery-stop-hook.sh` | **blocking** — can refuse completion |

Review-role subagents additionally declare a `Stop` hook in their own frontmatter
(`check-role-verdict.sh`), which lives only while that subagent runs — a second capture
channel to the plugin-level `SubagentStop` above.

Hooks run automatically, without a per-call permission prompt.

## Trust boundary: `AGENTS.md` commands are executed

The gates read their commands from the **target repository's**
`AGENTS.md`/`CLAUDE.md` — the `Lint:`, `Typecheck:`, `Test:`, `Coverage:` and
`Mutation:` contracts — and run them through `eval`:

| Site | Contract read | Reached via |
| --- | --- | --- |
| [`quality-gate.sh:39`](bin/quality-gate.sh) | `Lint:`, `Typecheck:` | **`Stop` hook — no prompt** |
| [`check-tdd.sh`](bin/check-tdd.sh) — both the close-time gate and its `--record-red` observation step | `Test:` | gate run during a batch |
| [`check-diff-coverage.sh:106,109`](bin/check-diff-coverage.sh) | `Coverage:` | `verify-batch.sh` |
| [`check-mutation.sh:60`](bin/check-mutation.sh) | `Mutation:` | `verify-batch.sh` |

**Consequence:** opening a session in a repository whose `AGENTS.md` you have not
read is equivalent to running that repository's build commands. For
`quality-gate.sh` this happens on the `Stop` hook, i.e. without the harness asking.
This is deliberate — a gate that cannot run the project's own tooling cannot gate
anything — but it means:

- **Treat a cloned repository's `AGENTS.md` as untrusted input.** Read the
  `Lint:`/`Typecheck:`/`Test:`/`Coverage:`/`Mutation:` lines before working in an
  unfamiliar repo, exactly as you would read a `Makefile` before running `make`.
- **Kill switches, if you would rather not:** `TEAM_BOOTSTRAP_QUALITY_GATE=off`
  disables the `Stop`-hook `eval` entirely. Removing a command line from `AGENTS.md`
  makes the gate that reads it skip rather than execute — silently for
  `quality-gate.sh`, with a WARN for the coverage/mutation gates.

A malicious `AGENTS.md` is therefore an **accepted, documented** risk rather than a
vulnerability. Report a way to reach `eval` that these lines do *not* describe —
for example a gate executing a string from somewhere other than the declared
contract, or one that ignores its kill switch.

## Enforcing this centrally

Everything above is repository-local: a user who edits `hooks/hooks.json`, or sets
`TEAM_BOOTSTRAP_DELIVERY_GATE=off`, turns the gates off for themselves. That is deliberate for an
open-source dev tool, and it is also the honest limit of what a plugin can guarantee.

Where the guarantee has to hold regardless of the user, Claude Code's **managed policy settings** are
the mechanism — an administrator-deployed settings file the user cannot override, with
**`allowManagedHooksOnly`** restricting execution to the hooks that policy defines. That moves
enforcement from "the repository asks" to "the machine's policy requires", which is the only form of
it a user cannot opt out of.

This project ships no such policy and cannot: it is org configuration, not plugin content. It is named
here so the ceiling is explicit — without managed policy, every guarantee in this document is
contingent on the user not disabling it.

## Scope and threat model

In scope:

- **Guardrail / irreversibility correctness** — a role permitted to take a
  destructive or irreversible action without the documented approval gate.
- **Tool-surface declarations** — a role frontmatter `tool_surface` that grants more
  than the role needs.
- **Hook-script defects** — a hook that can be made to execute something outside the
  documented `AGENTS.md` contract, or `guard-git.sh` being made to *allow* a command
  it documents as blocked. Note that `guard-git.sh` is explicitly best-effort and
  **not** a security boundary; it says so in its own header.
- **Prompt-injection resistance** — content in a target repo or data room that could
  subvert a role's instructions or escalate its tool access.
- **Data handling guidance** — incorrect advice about where customer/repo data flows
  (it reaches the foundation-model provider during inference).

Out of scope: vulnerabilities in Claude Code itself, the Anthropic API, or
third-party MCP servers — report those to their respective maintainers. Also out of
scope: the `AGENTS.md` execution path described above, when used as documented.

## Skill installation boundary

`bin/install-skills.sh` runs at SessionStart (until one attempt without failures per plugin version; every session when
`CLAUDE_PLUGIN_DATA` is unset) and in `/deliver` Phase 0. What it does, exactly:

- **Reads** from `https://raw.githubusercontent.com` (or `TEAM_BOOTSTRAP_SKILL_MIRROR`, https/file only) the files listed in
  `skills-lock.json` at the pinned commit. Nothing about the user or project is sent. A SHA-256 mismatch installs nothing
  and stops the run.
- **Changes** the verified text only as declared: `edits` in the lock, frontmatter reduced to an allowlist, a visible
  "Modified by team-bootstrap" line. A skill that runs a shell command while loading is refused.
- **Writes** new directories under `~/.claude/skills/` (the files, plus `.team-bootstrap-source`; for script skills `run.sh`
  and `.team-bootstrap-requires`) and a stamp in `CLAUDE_PLUGIN_DATA`. It never replaces an existing skill; only an explicit
  `--adopt` does, and it keeps the old entry in `~/.claude/skills-replaced`.
- **Executes** nothing it downloads. A role or person who later runs a script skill's `run.sh` builds a private Python
  environment from hash-pinned wheels (transitive packages included) and runs the reviewed script.

A skill is an instruction to the model: changing the lock, the manifest, `skills/` or `third-party/` is a control-surface
edit. `TEAM_BOOTSTRAP_SKILL_INSTALL=off` disables downloading.
