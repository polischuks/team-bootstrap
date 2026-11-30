#!/usr/bin/env bash
# third-party-roles.test.sh — ADR-0026. The 17 roles of the owner-approved role→skill map are led by a
# pinned third-party method, and no role depends on a skill that ships content to an outside service.
# Asserts the OUTCOME on the real tree and proves the gate can fail (a gate that cannot fail is decoration).
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here" || exit 1
fail=0
_c(){ if [ "$1" -eq 0 ]; then printf '  PASS %s\n' "$2"; else printf '  FAIL %s\n' "$2" >&2; fail=$((fail+1)); fi; }

# role:third-party method(s) — the map itself, stated here independently of the manifest under test.
MAP="ui-designer:frontend-design frontend-engineer:frontend-design product-marketer:product-marketing,copywriting
funnel-auditor:cro growth-marketer:customer-research market-analyst:competitor-profiling
product-manager:write-spec ux-researcher:synthesize-research stakeholder-communicator:stakeholder-update
cto-architect:code-architect test-designer:pr-test-analyzer incident-responder:incident-response
community-manager:community-marketing customer-success-manager:churn-prevention
customer-health-analyst:customer-health financial-analyst:unit-economics"

_file(){ if [ -f "agents/$1.md" ]; then echo "agents/$1.md"; else echo "references/roles/$1.md"; fi; }

EMBEDDED=" code-architect pr-test-analyzer "   # agent texts upstream, not skills: they stay inside the role
echo "each mapped role is CONNECTED to its pinned method, and the method ships with the plugin:"
for pair in $MAP; do
  role="${pair%%:*}"; f="$(_file "$role")"
  for m in $(printf '%s' "${pair#*:}" | tr ',' ' '); do
    case "$EMBEDDED" in
      *" $m "*)
        grep -qE "^<!-- BEGIN third-party:$m@[0-9a-f]{40} -->$" "$f" 2>/dev/null; _c $? "$role embeds $m (pinned agent text)"
        [ -s "third-party/$m/AGENT.upstream.txt" ]; _c $? "$m: upstream text is vendored" ;;
      *)
        [ -s "skills/$m/SKILL.md" ]; _c $? "$m ships as a plugin skill (installed with the plugin)"
        ls skills/"$m"/LICENSE* >/dev/null 2>&1; _c $? "$m: licence ships with it"
        ! grep -q "BEGIN third-party:$m@" "$f"; _c $? "$role does not embed $m"
        grep -qF "team-bootstrap:$m" "$f"; _c $? "$role names team-bootstrap:$m"
        case "$f" in agents/*)
          awk 'BEGIN{n=0}/^---$/{n++}n==1' "$f" | grep -qE "^  - team-bootstrap:$m$"; _c $? "$role preloads $m when dispatched (skills:)"
          awk 'BEGIN{n=0}/^---$/{n++}n==1&&/^tools:/' "$f" | grep -qw Skill; _c $? "$role can load $m when it runs inline (Skill tool)" ;;
        *)
          awk 'BEGIN{n=0}/^---$/{n++}n==1&&/allow:/' "$f" | grep -qw Skill; _c $? "$role can load $m (Skill in its tool surface)" ;;
        esac
        sec="$(awk '/^## Method precedence/{s=1;next}/^## /{s=0}s' "$f")"
        printf '%s' "$sec" | grep -qF "skills/$m/SKILL.md"; _c $? "$role has a last resort: read the shipped $m file"
        if [ "$role" = incident-responder ]; then printf '%s' "$sec" | grep -qi 'active incident'; _c $? "$role never stops an active incident over a missing skill"
        else printf '%s' "$sec" | grep -qF 'status: blocked'; _c $? "$role hands off status: blocked when $m cannot be loaded at all"; fi ;;
    esac
  done
  grep -q '^## Method precedence' "$f" 2>/dev/null; _c $? "$role states that the role contract outranks the method"
done
python3 -c "import json,sys;s=json.load(open('.claude-plugin/plugin.json')).get('skills') or [];sys.exit(0 if './' in s else 1)"
_c $? "plugin.json keeps the root SKILL.md loaded next to skills/ (a bare skills/ dir would drop it)"
grep -q 'deep-research' agents/discovery-research.md && grep -q 'WebSearch' agents/discovery-research.md
_c $? "discovery-research is led by deep-research with a stated WebSearch fallback"

echo "role contracts survive the replacement:"
for pair in $MAP discovery-research:x; do
  role="${pair%%:*}"; f="$(_file "$role")"
  grep -q '^## Mission' "$f"; _c $? "$role keeps its Mission"
  if [ "$f" = "agents/$role.md" ]; then grep -qF "role-output.schema.json" "$f"; else grep -q '^## Output Template' "$f"; fi
  _c $? "$role keeps its output contract"
done
awk 'BEGIN{n=0}/^---$/{n++}n==1&&/^tools:/{print}' agents/test-designer.md | grep -qE 'Write|Edit'
[ $? -ne 0 ]; _c $? "test-designer stays read-only (no Write/Edit)"

echo "what the skill does not cover is not lost (review H5, H6, M9):"
for pair in "product-marketer:five blanks" "product-marketer:alpha" "growth-marketer:CAC" "growth-marketer:kill criterion" "community-manager:De-escalate" "customer-success-manager:Orange" "ui-designer:4-base grid" "stakeholder-communicator:channel, audience" "ux-researcher:vocabulary" "test-designer:pyramid" "test-designer:red" "market-analyst:AI-displacement"; do
  f="$(_file "${pair%%:*}")"; awk '/^## House method/{s=1;next}/^## /{s=0}s' "$f" | grep -qi -- "${pair#*:}"; _c $? "${pair%%:*} keeps: ${pair#*:}"
done

echo "nothing routes text to an outside rewriting/search service by default:"
hits="$(grep -rlE '\b(humanize|humanize-ai-text|tavily-research)\b|(Skill: |\`)copywriter\b' agents references commands skills-manifest.json INSTALL.md 2>/dev/null || true)"
[ -z "$hits" ]; _c $? "no role, pipeline, command or manifest names humanize / humanize-ai-text / tavily-research / copywriter [${hits//$'\n'/ }]"

echo "the gate holds and can fail:"
bin/check-third-party.sh . >/dev/null 2>&1; _c $? "check-third-party is green on the tree"
bin/check-third-party.sh --self-test >/dev/null 2>&1; _c $? "check-third-party --self-test is green"
grep -q 'check-third-party.sh' bin/verify-batch.sh; _c $? "check-third-party is wired into verify-batch"
T="$(mktemp -d)"; cp -R agents references third-party skills .claude-plugin skills-manifest.json "$T/" 2>/dev/null
bin/check-third-party.sh "$T" >/dev/null 2>&1; _c $? "a faithful copy passes"
printf '\nextra line\n' >> "$T/skills/cro/SKILL.md"
bin/check-third-party.sh "$T" >/dev/null 2>&1; [ $? -eq 1 ]; _c $? "an edited skill is caught"
rm -rf "$T/skills/cro"
bin/check-third-party.sh "$T" >/dev/null 2>&1; [ $? -eq 1 ]; _c $? "a missing skill is caught (never silent)"
rm -rf "$T"

if [ "$fail" -eq 0 ]; then echo "third-party-roles.test.sh: OK"; exit 0; fi
echo "third-party-roles.test.sh: $fail case(s) FAILED" >&2; exit 1
