# ADR-0026 — Third-party methods lead mapped roles

- **Status:** Accepted (founder, 2026-11-30: replace the current roles per the owner's role→skill map)
- **Date:** 2026-11-30
- **Amends:** ADR-0024 — the role contract stays in the agent; its method may be a skill shipped in the same plugin
- **Relates to:** ADR-0025, constitution P3, P5, P7, P8, P11, P12

## Context

The owner's map assigns 17 roles to an external skill, strengthens 15 and leaves 20 as they are. Three facts shaped
how it is applied here:

1. A missing skill is silent. On Claude Code 2.1.326 a plugin agent whose `skills:` names an absent skill starts
   without it and reports nothing (measured, headless).
2. ADR-0024 removed the external catalog so a fresh install yields the full cast.
3. Roles run inline by default (#144), where a `skills:` preload does not apply at all.

Separately, `humanize` and `humanize-ai-text` send the text they process to outside services, `tavily-research`
needs a third-party account, and one local `copywriter` sample carries an invented customer count. Several roles
were **blocked** without the first two.

## Decision

1. **The 17 mapped roles are led by the mapped method.** 14 skills lead 14 roles, two upstream *agent* texts
   (`code-architect`, `pr-test-analyzer`) are embedded in theirs, and `discovery-research` uses the host's
   `deep-research` skill with a stated WebSearch fallback.
2. **Connect and install, do not ignore** (founder, 2026-11-30: a skill that is missing must be installed). The 14
   skills ship in the plugin's `skills/`, so installing the plugin installs them and a fresh install still needs no
   external catalog (ADR-0024). An agent preloads its skill (`skills:`); inline, the role loads it with the `Skill`
   tool and returns `blocked` if it cannot. `plugin.json` lists `"./"` because a bare `skills/` directory makes the
   host drop the root `SKILL.md` (measured).
   The other skills of `skills-manifest.json` are installed by `bin/install-skills.sh` from `skills-lock.json`
   (exact commit, SHA-256 per file, scripts only if they were read and listed), at the first session after install/update and in `/deliver` Phase 0.
   There is no host event for plugin installation, so SessionStart is the earliest point.
3. **Only the method is replaced.** Identity, mission, outputs, typed contract, rules and tool surface stay (one exception: `funnel-auditor` gained `Skill` to load its method).
   Loading order: preloaded, `Skill` tool, reading the shipped file; `blocked` only when all fail. An active incident
   never waits for a skill.
   `## Method precedence` says they outrank the method.
4. **A gate proves it.** `bin/check-third-party.sh` fails on a missing or edited skill, a missing licence, an unlisted
   file, a role that does not preload its skill, a drifted embedded block or a dropped root skill; it is wired into
   `verify-batch` and runs inside `install-skills.sh`.
5. **Two rules of `customer-health` are omitted** (the "act through connectors" and the "unattended runs" bullets): they
   widen what a role may do by itself, which P3/P5 reserve for the host and the owner. Later sections of that skill
   still describe accepted writes; the role's precedence section forbids any write.
6. **No role is blocked on, or by default routed through, a skill that sends content to an outside service.**
   `30x-seo-ai-visibility` (DataForSEO) and `image-generation` (Google Gemini) stay optional: they need the owner's
   account or key, say so in a notice, and ask for approval before a run. `humanize`, `humanize-ai-text`,
   `tavily-research` and `copywriter` leave the flow; blocking on them is removed.
7. The map's "strengthen" rows are not replacements and are out of scope. The four mandatory reviewers are unchanged.

## Consequences

- A role's effective prompt grows by the skill it loads (product-marketer by about 7K tokens). Long methods are a
  known risk for quality and cost. The 14 skill descriptions are listed in every session with the plugin enabled, and up to
  34 installed skills in every project of the user.
- The plugin now downloads text at session start when a skill is missing. It is pinned, hashed, never overwrites,
  and can be switched off (`TEAM_BOOTSTRAP_SKILL_INSTALL=off`).
- `persona-customer-support` left the manifest: it is a Gmail/Chat operating skill of another vendor's CLI, not
  persona modelling, and it acts on mail. Every other manifest skill has a pinned source, found through the
  owner's own skill lock and verified by folder hash.
- **A skill must work, not only be present.** Tool rights a skill grants itself are removed on install; paths of another
  runtime are rewritten (`image-generation`); scripts run in a private environment with exact versions
  (`bin/skill-run.sh`); `--doctor` names what is still needed. `web-performance-audit` ships without its upstream
  shell stub, which does not parse.
- **`data-storyteller` publishes no licence.** It is not copied; Anthropic's `statistical-analysis` and
  `data-visualization` (Apache-2.0) are installed in its place. An already installed copy is used as is.
- An already installed skill is never replaced, so a hand-installed old copy keeps its defects until removed.
- **P12 (no knowledge lost):** where a skill covers only part of a role, the house method stays under "House method (where
  the skill is silent)": product-marketer, growth-marketer, community-manager, customer-success-manager, ui-designer,
  stakeholder-communicator, ux-researcher, test-designer, market-analyst. Removed for good are only lists of external
  skills the mapped method replaces.
- **P8:** agents and playbooks are bumped, but no role here has a behavioural baseline (`evals/` is empty), so Layer 2
  could not run. The owner accepted the replacement without it; a per-role evaluation is owed.
- Evidence is thin. A pilot (one run per variant, Sonnet 5.5) favoured `write-spec` for `product-manager`; for
  `incident-responder` the mapped skill beat the old role but **lost to no role instructions at all**. No other
  mapped method has been measured. Re-evaluate per role before relying on it.
- The six mapped playbooks under `references/roles/` stay un-migrated; ADR-0025 and #153 still apply to them.
- Updates are manual: new commit, full re-read, regenerate.
