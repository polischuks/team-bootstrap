# Third-party methods

Texts written by others that lead team-bootstrap roles ([ADR-0026](../docs/adr/0026-third-party-role-methods.md)).
`manifest.json` pins every file: repository, commit, licence, SHA-256 and the roles it leads. Skills ship unchanged in
[`skills/`](../skills); `customer-health` is the one modified copy (its original is here, the omitted lines and the
reason are in the manifest). Two upstream agent texts are embedded in their roles; their originals are here.

| Method | Roles | Source | Commit | Licence |
|---|---|---|---|---|
| copywriting | product-marketer | github.com/coreyhaines31/marketingskills `skills/copywriting` | `2bf95edb4ebd37198ab7fd18b99ba95c2145ec64` | MIT |
| product-marketing | product-marketer | github.com/coreyhaines31/marketingskills `skills/product-marketing` | `2bf95edb4ebd37198ab7fd18b99ba95c2145ec64` | MIT |
| cro | funnel-auditor | github.com/coreyhaines31/marketingskills `skills/cro` | `2bf95edb4ebd37198ab7fd18b99ba95c2145ec64` | MIT |
| customer-research | growth-marketer | github.com/coreyhaines31/marketingskills `skills/customer-research` | `2bf95edb4ebd37198ab7fd18b99ba95c2145ec64` | MIT |
| competitor-profiling | market-analyst | github.com/coreyhaines31/marketingskills `skills/competitor-profiling` | `2bf95edb4ebd37198ab7fd18b99ba95c2145ec64` | MIT |
| community-marketing | community-manager | github.com/coreyhaines31/marketingskills `skills/community-marketing` | `2bf95edb4ebd37198ab7fd18b99ba95c2145ec64` | MIT |
| churn-prevention | customer-success-manager | github.com/coreyhaines31/marketingskills `skills/churn-prevention` | `2bf95edb4ebd37198ab7fd18b99ba95c2145ec64` | MIT |
| write-spec | product-manager | github.com/anthropics/knowledge-work-plugins `product-management/skills/write-spec` | `5e504ae11498f2b8daa30d86b7dab97b2ecd8092` | Apache-2.0 |
| synthesize-research | ux-researcher | github.com/anthropics/knowledge-work-plugins `product-management/skills/synthesize-research` | `5e504ae11498f2b8daa30d86b7dab97b2ecd8092` | Apache-2.0 |
| stakeholder-update | stakeholder-communicator | github.com/anthropics/knowledge-work-plugins `product-management/skills/stakeholder-update` | `5e504ae11498f2b8daa30d86b7dab97b2ecd8092` | Apache-2.0 |
| incident-response | incident-responder | github.com/anthropics/knowledge-work-plugins `engineering/skills/incident-response` | `5e504ae11498f2b8daa30d86b7dab97b2ecd8092` | Apache-2.0 |
| customer-health | customer-health-analyst | github.com/anthropics/knowledge-work-plugins `sales/skills/customer-health` | `5e504ae11498f2b8daa30d86b7dab97b2ecd8092` | Apache-2.0 |
| frontend-design | ui-designer, frontend-engineer | github.com/anthropics/claude-plugins-official `plugins/frontend-design/skills/frontend-design` | `0fbfda5a91f4adc311daca25acc99132f40f0b6e` | Apache-2.0 |
| unit-economics | financial-analyst | github.com/anthropics/financial-services `plugins/vertical-plugins/private-equity/skills/unit-economics` | `3e32c2287dcb637c184c01cc0ad82d6af7e9bb0f` | Apache-2.0 |
| code-architect | cto-architect | github.com/anthropics/claude-plugins-official `plugins/feature-dev/agents/code-architect.md` | `0fbfda5a91f4adc311daca25acc99132f40f0b6e` | Apache-2.0 |
| pr-test-analyzer | test-designer | github.com/anthropics/claude-plugins-official `plugins/pr-review-toolkit/agents/pr-test-analyzer.md` | `0fbfda5a91f4adc311daca25acc99132f40f0b6e` | Apache-2.0 |

Not taken: MCP servers, hooks, scripts, evals, connectors, other skills of those collections. The licence of each
text is next to it (`skills/<name>` or here); the modified Apache-2.0 copy carries a notice (section 4(b)).

Update one: take the new commit, read the whole text, replace the original, refresh the hashes and the commit in
`manifest.json`, run `bin/check-third-party.sh --write .`, update the table above and the one in
`references/role-registry.md`, then run the test suite. Never edit a skill or an embedded
block by hand. The remaining skills of the manifest are pinned in [`skills-lock.json`](../skills-lock.json).
