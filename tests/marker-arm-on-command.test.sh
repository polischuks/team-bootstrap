#!/usr/bin/env bash
# marker-arm-on-command.test.sh — a delivery run is armed by INVOKING the command, never by mentioning it;
# and a pin that names no run must not let the gates pass in silence while a run is armed.
#
# OBSERVED 2026-11-30, twice: a subagent's report that contained the words "/deliver mvp", and a user message
# that quoted the command in the middle of a sentence, each created .runs/deliver-run/RUN (intends_code:true)
# and re-pointed .runs/current. The Stop hook then blocked a session in which nobody had started a delivery.
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
unset TEAM_BOOTSTRAP_RUN TEAM_BOOTSTRAP_DELIVERY_GATE
fail=0
_c(){ if [ "$1" = "$2" ]; then printf '  PASS %s\n' "$3"; else printf '  FAIL %s (got [%s] want [%s])\n' "$3" "$1" "$2" >&2; fail=$((fail+1)); fi; }
R="$(mktemp -d)"; trap 'rm -rf "$R"' EXIT
_repo(){ T="$R/t$RANDOM$RANDOM"; mkdir -p "$T/specs/alpha"; ( cd "$T" && git init -q && git config user.email t@t && git config user.name t && echo x > specs/alpha/spec.md && git add -A && git commit -qm i ); }
_json(){ P="$1" python3 -c 'import json,os;print(json.dumps({"session_id":"s","cwd":"/w/deliver/x","hook_event_name":"UserPromptSubmit","prompt":os.environ["P"]}))'; }
_hook(){ ( cd "$T" && bash "$here/bin/delivery-marker-init.sh" ) >"$R/out" 2>/dev/null; }
_runs(){ ls "$T/.runs" 2>/dev/null | grep -v '^current$' | tr '\n' ' ' | sed 's/ $//'; }
_arm(){ _repo; _json "$1" | _hook; _runs; }
NL=$'\n'

echo "a mention does not arm:"
_c "$(_arm "Another Claude session sent a message:${NL}<agent-message from=\"x\">${NL}  H1. /deliver mvp installs nothing; see commands/deliver.md${NL}</agent-message>")" "" "a subagent's report"
_c "$(_arm 'Выполни эту задачу здесь: «Хук: прогон только от команды `/deliver`»')" "" "a quoted command inside a sentence"
_c "$(_arm 'why does /team-bootstrap:deliver full specs/alpha block?')" "" "a question about the command"
_c "$(_arm "<task-notification>${NL}<summary>ran /deliver full specs/alpha</summary>${NL}</task-notification>")" "" "a task notification"
_c "$(_arm "<system-reminder>/deliver mvp specs/alpha</system-reminder>")" "" "a system reminder"
_c "$(_arm "<pasted_content>${NL}/deliver mvp specs/alpha${NL}</pasted_content>")" "" "pasted text"
_c "$(_arm '/delivery notes for the team')" "" "another word that starts like the command"
_c "$(_arm '/help :deliver')" "" "another command that names it"
_c "$(_arm 'see https://example.com/deliver and docs/deliver')" "" "a URL or path"
_repo; printf '%s' '{"prompt":"hello","cwd":"/x/deliver","transcript":"/deliver mvp"}' | _hook; _c "$(_runs)" "" "the command in another field of the payload"
_repo; printf '%s' '{"prompt":"say \"/deliver mvp\" \\ now","cwd":"/x"}' | _hook; _c "$(_runs)" "" "escaped quotes in the prompt"
_repo; printf '{"prompt":' | _hook; _c "$?$(_runs)" "0" "a truncated payload neither arms nor fails"
_repo; _json "please /deliver mvp" | _hook; _c "$(cat "$R/out")" "" "and says nothing to the model"

echo "an invocation arms:"
_c "$(_arm '/deliver mvp specs/alpha')" "alpha" "/deliver with a spec"
_c "$(_arm "  ${NL}/team-bootstrap:deliver full specs/alpha/spec.md")" "alpha" "the namespaced command after leading whitespace"
_c "$(_arm '/deliver "add OAuth"')" "deliver-run" "a description"
_c "$(_arm '/deliver')" "deliver-run" "the bare command"
_c "$(_arm '/team-bootstrap:commands:deliver specs/alpha')" "alpha" "the legacy namespaced form"
_c "$(_arm '/team-bootstrap:team-bootstrap full specs/alpha')" "alpha" "a direct pipeline run with a code tier"
_c "$(_arm '/team-bootstrap:team-bootstrap audit specs/alpha')" "" "an analysis pipeline still does not arm"
_c "$(_arm "<command-message>team-bootstrap:deliver</command-message>${NL}<command-name>/team-bootstrap:deliver</command-name>${NL}<command-args>mvp specs/alpha</command-args>")" "alpha" "the host's expanded command form"
_repo; printf '%s' '/team-bootstrap:deliver specs/alpha' | _hook; _c "$(_runs)" "alpha" "a raw (non-JSON) payload"
_repo; _json '/deliver mvp specs/alpha' | _hook; _c "$(grep -o '"pipeline":"[a-z-]*"' "$T/.runs/alpha/RUN")" '"pipeline":"mvp"' "the tier token is still read"
_c "$(_arm "/deliver specs/alpha${NL}${NL}Do not touch specs/beta or references/roles.")" "alpha" "text after the command does not change the run"

echo "the model invoking the skill itself arms too (no prompt carries the command then):"
_skill(){ printf '{"hook_event_name":"PreToolUse","tool_name":"Skill","tool_input":{"skill":"%s","args":"%s"}}' "$1" "$2"; }
_repo; _skill team-bootstrap:deliver 'mvp specs/alpha' | _hook; _c "$(_runs)" "alpha" "Skill team-bootstrap:deliver"
_repo; _skill team-bootstrap:write-spec 'about /deliver specs/alpha' | _hook; _c "$(_runs)" "" "another skill whose arguments mention it"
_repo; printf '{"hook_event_name":"PreToolUse","tool_name":"Bash","tool_input":{"command":"echo /deliver mvp"}}' | _hook; _c "$(_runs)" "" "a shell command that mentions it"
python3 - "$here/hooks/hooks.json" <<'PY'
import json, sys
h = json.load(open(sys.argv[1]))["hooks"]
ok = any(e.get("matcher") == "Skill" and any("delivery-marker-init.sh" in x["command"] for x in e["hooks"]) for e in h["PreToolUse"])
sys.exit(0 if ok else 1)
PY
_c "$?" 0 "hooks.json registers it on PreToolUse[Skill]"

echo "a pin that names no run is loud while another run is armed:"
_repo; _json '/deliver mvp specs/alpha' | _hook
for g in check-delivery.sh check-role-dispatch.sh check-review-ack.sh "check-role-verdict.sh --gate" verify-batch.sh; do
  # shellcheck disable=SC2086
  out="$(cd "$T" && TEAM_BOOTSTRAP_RUN=ghost bash "$here"/bin/$g . 2>&1 </dev/null)"; rc=$?
  _c "$([ "$rc" -ne 0 ] && printf '%s' "$out" | grep -q "TEAM_BOOTSTRAP_RUN=ghost" && echo loud || echo "silent rc=$rc")" loud "$g"
done
printf '%s\n' '{"id":"B1","kind":"code","status":"announced"}' > "$T/.runs/alpha/batches.jsonl"
( cd "$T" && echo code > app.js && git add app.js && git commit -qm code )
( cd "$T" && TEAM_BOOTSTRAP_RUN=alpha bash "$here/bin/delivery-stop-hook.sh" </dev/null >/dev/null 2>&1 ); _c "$?" 2 "control: the armed run itself blocks the stop"
out="$(cd "$T" && TEAM_BOOTSTRAP_RUN=ghost bash "$here/bin/delivery-stop-hook.sh" </dev/null 2>&1)"; rc=$?
_c "$rc" 2 "the Stop hook judges the armed run instead of allowing the stop"
( cd "$T" && rm -rf .runs/alpha .runs/current ); out="$(cd "$T" && TEAM_BOOTSTRAP_RUN=ghost bash "$here/bin/check-delivery.sh" . 2>&1)"; _c "$?" 0 "no armed run: the pin changes nothing"
_repo; _json '/deliver mvp specs/alpha' | _hook; out="$(cd "$T" && TEAM_BOOTSTRAP_RUN=alpha bash "$here/bin/check-role-dispatch.sh" . 2>&1)"; _c "$(printf '%s' "$out" | grep -c 'names no run')" 0 "a valid pin is not reported"
( cd "$T" && TEAM_BOOTSTRAP_RUN=_none bash "$here/bin/check-role-dispatch.sh" . >/dev/null 2>&1 ); _c "$?" 0 "the isolation form (_name) is exempt"
mkdir -p "$T/.runs/ghost2"; ( cd "$T" && TEAM_BOOTSTRAP_RUN=ghost2 bash "$here/bin/check-role-dispatch.sh" . >/dev/null 2>&1 ); _c "$?" 1 "a run directory whose marker was removed counts as no run"
_repo; _json '/deliver mvp specs/alpha' | ( cd "$T" && TEAM_BOOTSTRAP_RUN=ghost bash "$here/bin/delivery-marker-init.sh" ) > "$R/out" 2>/dev/null; _c "$(grep -c 'TEAM_BOOTSTRAP_RUN=ghost' "$R/out")" 1 "arming under a foreign pin tells the model at once"

if [ "$fail" -eq 0 ]; then echo "marker-arm-on-command.test.sh: OK"; exit 0; fi
echo "marker-arm-on-command.test.sh: $fail case(s) FAILED" >&2; exit 1
