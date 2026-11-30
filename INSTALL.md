# Installation

team-bootstrap ships as a Claude Code **plugin** — skills, commands, and the delivery-gate
**hooks** (`hooks/hooks.json`). Install it *as a plugin* so the harness registers those hooks.
A bare `git clone` into `~/.claude/plugins/` is **not** a plugin install — Claude Code may surface
the commands it finds, but it never registers the plugin or its hooks, and `${CLAUDE_PLUGIN_ROOT}`
is never set. Use one of the methods below.

## Method 1 (recommended): Marketplace

This repository is its own [marketplace](.claude-plugin/marketplace.json). In the Claude Code CLI:

```text
/plugin marketplace add polischuks/team-bootstrap
/plugin install team-bootstrap@team-bootstrap
```

No `/plugin` panel (CI, scripts, or an embedded client)? Use the non-interactive subcommands:

```bash
claude plugin marketplace add polischuks/team-bootstrap
claude plugin install team-bootstrap@team-bootstrap
```

This registers the commands, skills, **and** `hooks/hooks.json` (the delivery gate). Update later
with `/plugin marketplace update team-bootstrap`; remove with `/plugin uninstall team-bootstrap@team-bootstrap`.

## Method 2: Skills-directory auto-load (no marketplace)

Claude Code auto-loads any directory under your skills dir that carries a `.claude-plugin/plugin.json`
as a plugin (`team-bootstrap@skills-dir`), hooks included — no install step:

```bash
git clone https://github.com/polischuks/team-bootstrap ~/.claude/skills/team-bootstrap
```

Restart Claude Code (or `/reload-plugins`). Project-local variant — clone into
`<your-repo>/.claude/skills/team-bootstrap` (available only in that repo, and only after you trust
the folder).

## Method 3: Direct load (development)

Point Claude Code at a local checkout for the current session — best while editing the plugin itself:

```bash
git clone https://github.com/polischuks/team-bootstrap
claude --plugin-dir ./team-bootstrap
```

Run `/reload-plugins` to pick up edits without restarting.

## Verify the install

```text
/team-bootstrap role product-ba "Stub: write a one-line requirement for a no-op endpoint"
```

A structured handoff with `status: completed` means the plugin loaded. To confirm the **hooks**
registered too: run `/plugin` and check team-bootstrap lists its hooks, or start a `/deliver` run
and confirm `.runs/<run>/RUN` appears with `"source":"harness"` (only the `UserPromptSubmit` hook
writes that).

> **Hooks need a client that runs plugin hooks.** The Claude Code CLI does. Some embedded/agent
> surfaces load a plugin's skills and commands but do **not** execute its hooks; there the delivery
> gate still runs via the explicit steps in `/deliver` (`bin/verify-batch.sh` / `bin/check-delivery.sh`)
> and the CI backstop — you just don't get the automatic `UserPromptSubmit`/`Stop` enforcement.

## Project setup

For each project where you'll use team-bootstrap, add an `AGENTS.md` to the repository root.

1. Copy the template:
   ```bash
   cp ~/.claude/skills/team-bootstrap/examples/AGENTS.md.template ./AGENTS.md
   ```
2. Fill in build/test/style/security/scoping fields. See [references/agents-md-contract.md](references/agents-md-contract.md) for required fields and per-role consumption.

If your project already uses `CLAUDE.md`, team-bootstrap will read that as a fallback. The contract is the same.

## Enterprise: managed policy settings

The install methods above are user-level: the user who installs the plugin can also remove it, edit
`hooks.json`, or set `TEAM_BOOTSTRAP_DELIVERY_GATE=off`. That is correct for an individual, and wrong
for an organisation that needs the gates to hold regardless of who is at the keyboard.

Claude Code's **managed policy settings** are the supported path. An administrator deploys the settings
file to the OS policy location, and its contents cannot be overridden by user or project settings:

| Platform | Managed policy location |
| --- | --- |
| macOS | `/Library/Application Support/ClaudeCode/managed-settings.json` |
| Linux / WSL | `/etc/claude-code/managed-settings.json` |
| Windows | `C:\ProgramData\ClaudeCode\managed-settings.json` |

Two keys matter here:

- **`allowManagedHooksOnly`** — when true, only hooks defined in managed settings run. User- and
  project-level hooks are ignored entirely. This is what makes the delivery gates non-removable: a
  developer cannot disable them by editing a file in the repository or in their home directory.
- **`permissions`** — the other of the two deterministic enforcement mechanisms. A hook filter like
  `if: "Bash(git *)"` is **best-effort and fail-open** by design; a hard prohibition belongs in
  `permissions`, not in a hook. See [references/hooks.md](references/hooks.md).

**The trade-off to weigh before deploying this.** `allowManagedHooksOnly` means the plugin's own
`hooks/hooks.json` no longer runs unless its entries are copied into managed settings — so the
administrator becomes responsible for keeping them in step with plugin upgrades. Version-pin the
plugin (`.claude-plugin/marketplace.json`) if you take this path, and re-check the hook list on each
upgrade; a managed settings file that has silently fallen behind is a gate that is not running.

Read [SECURITY.md](SECURITY.md) first regardless: the gates `eval` commands out of the target
repository's `AGENTS.md`, and that trust boundary does not change under managed settings.

## Optional: MCP servers

team-bootstrap roles can integrate with MCP servers for GitHub, Linear, Slack, etc. The skill itself does not bundle MCP servers — it only declares which servers each role uses in its frontmatter. Configure servers separately in Claude Code's MCP settings. See [references/mcp-integration.md](references/mcp-integration.md).

## Optional: Tracing backend

For production runs with replay and grading, configure an OpenTelemetry-compatible backend (Langfuse, Phoenix, Datadog, Honeycomb). The skill emits OTel GenAI semantic-convention spans; backend is your choice. See [references/tracing.md](references/tracing.md).

## Optional: Eval suite

For prompt-regression gating on role edits, scaffold the eval directory:

```bash
cp -r ~/.claude/skills/team-bootstrap/evals ./evals
```

See [evals/README.md](evals/README.md) for format.

## Skills

Nothing has to be installed by hand.

- **Skills that lead roles** (14) ship inside the plugin in [`skills/`](skills) and are installed with it. Which role is led
  by which skill: [role registry](references/role-registry.md).
- **Skills roles use** are listed below. [`bin/install-skills.sh`](bin/install-skills.sh) installs the missing ones into
  `~/.claude/skills/` from the pinned commits in [`skills-lock.json`](skills-lock.json). It runs in the first session after
  the plugin is installed or updated, and in `/deliver` Phase 0. On a client that runs no hooks, and before an `audit-dd`
  or `l2p` run, start it yourself:

```bash
bin/install-skills.sh                # install what is missing, every pipeline
bin/install-skills.sh --dry-run      # what would be installed, from where
bin/install-skills.sh --doctor       # per skill: ready, or what it still needs
bin/install-skills.sh --adopt NAME   # replace a hand-installed copy that cannot work here (the old one is kept)
```

How it protects you: the exact commit, a SHA-256 per file checked before anything is moved into place, frontmatter reduced
to an allowlist (a skill cannot grant itself tools or hooks), no load-time shell commands, scripts only where the code was
read. An existing skill is never overwritten. A download that is not the reviewed text stops the run. Scripts run through
the skill's `run.sh` in a private environment under `~/.cache/team-bootstrap` with hash-pinned packages.

The skills are placed in your **global** skills directory, so they are listed in every project. Switch the automatic
installation off with `TEAM_BOOTSTRAP_SKILL_INSTALL=off` (Phase 0 still reports what is missing).

Three optional skills need something only you have: `image-generation` a `GEMINI_API_KEY`, `30x-seo-ai-visibility` a
DataForSEO account (`~/.config/dataforseo/auth`), `backlink-analyzer` the data of your SEO tool.

| Skill | Tier | Pipelines | Source |
|---|---|---|---|
| `idea-refine` | required | full | addyosmani/agent-skills (MIT) |
| `brief` | recommended | full | calm-north/seojuice-skills (MIT) |
| `code-review-and-quality` | recommended | full | addyosmani/agent-skills (MIT) |
| `competitor-analysis` | recommended | full | aj-geddes/useful-ai-prompts (MIT) |
| `data-storyteller` | recommended | audit-dd, full | not copied (no licence); `statistical-analysis`, `data-visualization` instead |
| `documentation-and-adrs` | recommended | full | addyosmani/agent-skills (MIT) |
| `doubt-driven-development` | recommended | full | addyosmani/agent-skills (MIT) |
| `frontend-ui-engineering` | recommended | full | addyosmani/agent-skills (MIT) |
| `planning-and-task-breakdown` | recommended | full | addyosmani/agent-skills (MIT) |
| `research-synthesis` | recommended | audit-dd, full | anthropics/knowledge-work-plugins (Apache-2.0) |
| `spec-driven-development` | recommended | full | addyosmani/agent-skills (MIT) |
| `test-driven-development` | recommended | full | addyosmani/agent-skills (MIT) |
| `web-scraper` | recommended | audit-dd, full, l2p | guia-matthieu/clawfu-skills (MIT) |
| `30x-seo-ai-visibility` | optional | full | norahe0304-art/30x-seo (MIT) |
| `ai-seo` | optional | full | coreyhaines31/marketingskills (MIT) |
| `anthropic-skills:docx` | optional | audit-dd | provided by the account |
| `anthropic-skills:pdf` | optional | audit-dd | provided by the account |
| `anthropic-skills:xlsx` | optional | audit-dd | provided by the account |
| `api-and-interface-design` | optional | full | addyosmani/agent-skills (MIT) |
| `backlink-analyzer` | optional | full | aaron-he-zhu/seo-geo-claude-skills (Apache-2.0) |
| `browser-testing-with-devtools` | optional | full | addyosmani/agent-skills (MIT) |
| `ci-cd-and-automation` | optional | full | addyosmani/agent-skills (MIT) |
| `code-simplification` | optional | full | addyosmani/agent-skills (MIT) |
| `context-engineering` | optional | full | addyosmani/agent-skills (MIT) |
| `debugging-and-error-recovery` | optional | full | addyosmani/agent-skills (MIT) |
| `deprecation-and-migration` | optional | full | addyosmani/agent-skills (MIT) |
| `git-workflow-and-versioning` | optional | full | addyosmani/agent-skills (MIT) |
| `image-generation` | optional | full | bytedance/deer-flow (MIT) |
| `incremental-implementation` | optional | full | addyosmani/agent-skills (MIT) |
| `performance-optimization` | optional | full | addyosmani/agent-skills (MIT) |
| `security-and-hardening` | optional | full | addyosmani/agent-skills (MIT) |
| `seo-aeo-best-practices` | optional | full | sanity-io/agent-toolkit (MIT) |
| `shipping-and-launch` | optional | full | addyosmani/agent-skills (MIT) |
| `social-media-posts` | optional | full | jezweb/claude-skills (MIT) |
| `source-driven-development` | optional | full | addyosmani/agent-skills (MIT) |
| `web-performance-audit` | optional | full | aj-geddes/useful-ai-prompts (MIT) |

`mvp`, `single-thread`, `audit` and `incident` use the `full` list.

## Uninstall

```bash
rm -rf ~/.claude/plugins/team-bootstrap
rm -rf ~/.claude/skills/team-bootstrap
rm -rf .claude/skills/team-bootstrap
```

Skills the plugin installed carry a `.team-bootstrap-source` file in `~/.claude/skills/<name>/`; replaced copies are in
`~/.claude/skills-replaced`, script environments in `~/.cache/team-bootstrap`.

Project `AGENTS.md` and `evals/` directories remain.
