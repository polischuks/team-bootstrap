#!/usr/bin/env bash
# install-skills.test.sh — a skill a role needs is INSTALLED when missing, never silently ignored.
# Hermetic: a throw-away HOME and a file:// mirror; no network, nothing written outside the temp dir.
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
fail=0
_c(){ if [ "$1" -eq 0 ]; then printf '  PASS %s\n' "$2"; else printf '  FAIL %s\n' "$2" >&2; fail=$((fail+1)); fi; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
H="$T/home"; P="$T/plugin"; MIR="$T/mirror"; SHA="$(printf 'b%.0s' $(seq 40))"
mkdir -p "$H/.claude/skills" "$P/bin" "$MIR/o/r/$SHA/skills/alpha" "$MIR/o/r/$SHA/skills/beta"
cp "$here/bin/install-skills.sh" "$here/bin/check-third-party.sh" "$P/bin/" 2>/dev/null
printf -- '---\nname: alpha\n---\nA\n' > "$MIR/o/r/$SHA/skills/alpha/SKILL.md"; printf 'MIT\n' > "$MIR/o/r/$SHA/skills/alpha/LICENSE"
printf -- '---\nname: beta\n---\nB\n' > "$MIR/o/r/$SHA/skills/beta/SKILL.md"
_lock(){ python3 - "$P" "$MIR/o/r/$SHA" "$SHA" <<'PY'
import hashlib, json, os, sys
p, m, sha = sys.argv[1:4]
h = lambda f: hashlib.sha256(open(os.path.join(m, f), "rb").read()).hexdigest()
L = {n: {"repo": "o/r", "commit": sha, "license": "MIT", "files": {f: {"path": f"skills/{n}/{f}", "sha256": h(f"skills/{n}/{f}")} for f in fs}} for n, fs in (("alpha", ["SKILL.md", "LICENSE"]), ("beta", ["SKILL.md"]))}
json.dump({"skills": L}, open(p + "/skills-lock.json", "w"))
json.dump({"pipelines": {"full": {"required": [{"name": "alpha", "used_by": ["x"]}], "recommended": [{"name": "beta", "used_by": ["x"]}], "optional": [{"name": "gamma", "used_by": ["x"]}]}}}, open(p + "/skills-manifest.json", "w"))
PY
}
run(){ HOME="$H" TEAM_BOOTSTRAP_SKILL_MIRROR="file://$MIR" "$P/bin/install-skills.sh" "$@"; }
_lock
[ -x "$here/bin/install-skills.sh" ]; _c $? "bin/install-skills.sh exists"
out="$(run --dry-run full 2>&1)"; printf '%s' "$out" | grep -q 'alpha'; _c $? "--dry-run names what would be installed"
[ ! -e "$H/.claude/skills/alpha" ]; _c $? "--dry-run writes nothing"
out="$(run full 2>&1)"; rc=$?
[ -f "$H/.claude/skills/alpha/SKILL.md" ] && [ -f "$H/.claude/skills/alpha/LICENSE" ]; _c $? "a missing required skill is installed with its licence"
[ -f "$H/.claude/skills/beta/SKILL.md" ]; _c $? "a missing recommended skill is installed"
printf '%s' "$out" | grep -q 'gamma'; _c $? "a skill with no pinned source is named, not ignored"
[ "$rc" -eq 2 ]; _c $? "an optional skill without a source gives exit 2, not 0 (got $rc)"
printf 'mine\n' > "$H/.claude/skills/alpha/SKILL.md"; run full >/dev/null 2>&1
[ "$(cat "$H/.claude/skills/alpha/SKILL.md")" = "mine" ]; _c $? "an existing skill is never overwritten"
rm -rf "$H/.claude/skills/alpha"; printf 'tampered\n' >> "$MIR/o/r/$SHA/skills/alpha/SKILL.md"
run full >/dev/null 2>&1; rc=$?
[ ! -e "$H/.claude/skills/alpha" ]; _c $? "a hash mismatch installs nothing"
[ "$rc" -eq 1 ]; _c $? "a required skill that cannot be installed blocks (exit 1, got $rc)"
ls -A "$H/.claude/skills" | grep -q '^\.tb-'; [ $? -ne 0 ]; _c $? "no partial directory is left behind"
python3 - "$P" <<'PY'
import json, sys
p = sys.argv[1] + "/skills-lock.json"; d = json.load(open(p)); f = d["skills"]["beta"]["files"]
f["../../evil"] = dict(f["SKILL.md"]); json.dump(d, open(p, "w"))
PY
rm -rf "$H/.claude/skills/beta"; run full >/dev/null 2>&1
[ ! -e "$H/.claude/evil" ] && [ ! -e "$H/evil" ] && [ ! -e "$H/.claude/skills/beta" ]; _c $? "a lock entry that escapes the skill directory is refused"
_lock; rm -rf "$H/.claude/skills/alpha"; ( TEAM_BOOTSTRAP_SKILL_INSTALL=off run full >/dev/null 2>&1 ); rc=$?
[ ! -e "$H/.claude/skills/alpha" ] && [ "$rc" -eq 1 ]; _c $? "the kill-switch installs nothing and still reports the missing required skill"

echo "a skill must WORK, not only be present:"
R="$T/rich"; mkdir -p "$R/bin" "$MIR/o/r/$SHA/skills/kit/scripts" "$MIR/o/r/$SHA/skills/sub"; cp "$here"/bin/install-skills.sh "$here"/bin/skill-run.sh "$R/bin/" 2>/dev/null
printf -- '---\nname: kit\nallowed-tools:\n  - Bash\n  - Read\ndescription: d\n---\n\nrun /mnt/skills/kit/scripts/a.py\n' > "$MIR/o/r/$SHA/skills/kit/SKILL.md"
printf 'import os,sys\nprint("ran", *sys.argv[1:])\n' > "$MIR/o/r/$SHA/skills/kit/scripts/a.py"; printf 'MIT\n' > "$MIR/o/r/$SHA/skills/kit/LICENSE"
printf -- '---\nname: sub\n---\nS\n' > "$MIR/o/r/$SHA/skills/sub/SKILL.md"
_rich(){ python3 - "$R" "$MIR/o/r/$SHA" "$SHA" "${1:-code}" <<'PY'
import hashlib, json, os, sys
p, m, sha, variant = sys.argv[1:5]
h = lambda f: hashlib.sha256(open(os.path.join(m, f), "rb").read()).hexdigest()
E = lambda n, fs, **k: dict({"repo": "o/r", "commit": sha, "license": "MIT", "files": {f: {"path": f"skills/{n}/{f}", "sha256": h(f"skills/{n}/{f}")} for f in fs}}, **k)
kit = E("kit", ["SKILL.md", "LICENSE", "scripts/a.py"], edits={"SKILL.md": [["/mnt/skills/kit/", "~/.claude/skills/kit/"]]}, requires={"env": ["TB_TEST_KEY"], "python": []})
if variant == "code": kit["code"] = ["scripts/a.py"]
if variant == "badedit": kit["code"] = ["scripts/a.py"]; kit["edits"] = {"SKILL.md": [["no such text", "x"]]}
orig = {"repo": "o/r", "commit": sha, "license": None, "files": {}, "substitute": ["sub"]}
json.dump({"skills": {"kit": kit, "orig": orig, "sub": E("sub", ["SKILL.md"])}}, open(p + "/skills-lock.json", "w"))
json.dump({"pipelines": {"full": {"required": [], "recommended": [{"name": "kit", "used_by": ["x"]}, {"name": "orig", "used_by": ["x"]}], "optional": []}}}, open(p + "/skills-manifest.json", "w"))
PY
}
rich(){ HOME="$H" TEAM_BOOTSTRAP_SKILL_MIRROR="file://$MIR" "$R/bin/install-skills.sh" "$@"; }
K="$H/.claude/skills/kit"
_rich nocode; rich full >/dev/null 2>&1; [ ! -e "$K" ]; _c $? "a script that is not on the reviewed code list is refused"
_rich badedit; rich full >/dev/null 2>&1; [ ! -e "$K" ]; _c $? "a declared edit that no longer applies installs nothing"
_rich code; out="$(rich full 2>&1)"; rc=$?
[ -f "$K/scripts/a.py" ]; _c $? "a reviewed script is installed"
grep -q '~/.claude/skills/kit/scripts/a.py' "$K/SKILL.md" && ! grep -q '/mnt/' "$K/SKILL.md"; _c $? "the declared edit makes the skill usable here"
! grep -q 'allowed-tools' "$K/SKILL.md" && ! grep -q '^  - Bash' "$K/SKILL.md" && grep -q '^description: d' "$K/SKILL.md"; _c $? "tool rights a skill grants itself are removed, the rest of the frontmatter stays"
grep -q 'Modified by team-bootstrap' "$K/SKILL.md"; _c $? "a modified skill says so"
printf '%s' "$out" | grep -q 'TB_TEST_KEY'; _c $? "what the skill still needs from the owner is named"
[ ! -e "$H/.claude/skills/orig" ] && [ -f "$H/.claude/skills/sub/SKILL.md" ]; _c $? "an unlicensed skill is not copied; its licensed substitute is installed"
[ "$rc" -eq 0 ]; _c $? "a present substitute satisfies the manifest (exit 0, got $rc)"
HOME="$H" "$R/bin/install-skills.sh" --doctor full 2>/dev/null | grep -qE '^needs +kit'; _c $? "--doctor reports a skill that cannot work yet"
HOME="$H" TB_TEST_KEY=1 "$R/bin/install-skills.sh" --doctor full 2>/dev/null | grep -qE '^ready +kit'; _c $? "--doctor reports it ready once the need is met"
[ -x "$K/run.sh" ] && [ "$(HOME="$H" "$K/run.sh" scripts/a.py hello 2>/dev/null)" = "ran hello" ]; _c $? "run.sh runs the skill's script"
HOME="$H" "$K/run.sh" ../../evil.py >/dev/null 2>&1; [ $? -eq 64 ]; _c $? "run.sh refuses a path outside the skill"

rm -rf "$K"; mkdir -p "$T/elsewhere/kit"; printf 'old /mnt/ copy\n' > "$T/elsewhere/kit/SKILL.md"; ln -s "$T/elsewhere/kit" "$K"
HOME="$H" TB_TEST_KEY=1 "$R/bin/install-skills.sh" --doctor full 2>/dev/null | grep -E '^needs +kit' | grep -q -- '--adopt kit'; _c $? "an old copy that cannot work here is reported with the way out, not called ready"
rich full >/dev/null 2>&1; [ "$(cat "$K/SKILL.md")" = "old /mnt/ copy" ]; _c $? "a normal run still leaves the old copy alone"
rich --adopt nope >/dev/null 2>&1; [ $? -eq 1 ]; _c $? "--adopt of an unknown skill fails"
rich --adopt kit >/dev/null 2>&1; [ -x "$K/run.sh" ] && [ ! -L "$K" ]; _c $? "--adopt installs the pinned copy"
[ "$(cat "$T/elsewhere/kit/SKILL.md")" = "old /mnt/ copy" ] && ls -d "$H"/.claude/skills-replaced/kit-* >/dev/null 2>&1; _c $? "--adopt keeps the old copy (link target untouched, entry moved aside)"

echo "review findings (2026-11-30):"
run bogus >/dev/null 2>&1; [ $? -eq 64 ]; _c $? "an unknown pipeline is an error, not a vacuous success"
python3 - "$P" <<'PY'
import json, sys
p = sys.argv[1] + "/skills-manifest.json"; d = json.load(open(p)); d["aliases"] = {"mvp": "full"}; json.dump(d, open(p, "w"))
PY
rm -rf "$H/.claude/skills/beta"; run mvp >/dev/null 2>&1; [ -f "$H/.claude/skills/beta/SKILL.md" ]; _c $? "an aliased pipeline installs what it needs"
rm -rf "$H/.claude/skills/beta"; printf 'x\n' >> "$MIR/o/r/$SHA/skills/beta/SKILL.md"; printf -- '---\nname: alpha\n---\nA\n' > "$MIR/o/r/$SHA/skills/alpha/SKILL.md"; run full >/dev/null 2>&1; rc=$?
[ "$rc" -eq 1 ]; _c $? "a tampered download blocks whatever the tier (exit 1, got $rc)"
printf -- '---\nname: beta\n---\nB\n' > "$MIR/o/r/$SHA/skills/beta/SKILL.md"
D="$T/data"; mkdir -p "$D"; rm -rf "$H/.claude/skills/beta"
CLAUDE_PLUGIN_DATA="$D" run --session full </dev/null >/dev/null 2>&1; [ -f "$H/.claude/skills/beta/SKILL.md" ]; _c $? "the session form installs what is missing"
rm -rf "$H/.claude/skills/beta"; CLAUDE_PLUGIN_DATA="$D" run --session full </dev/null >/dev/null 2>&1; [ ! -e "$H/.claude/skills/beta" ]; _c $? "the session form tries once per plugin version"
rm -f "$D"/skills-attempted-*; printf 'x\n' >> "$MIR/o/r/$SHA/skills/beta/SKILL.md"; CLAUDE_PLUGIN_DATA="$D" run --session full </dev/null >/dev/null 2>&1; rc=$?
[ "$rc" -eq 0 ] && ! ls "$D"/skills-attempted-* >/dev/null 2>&1; _c $? "a failed attempt never breaks the session and is retried next time"
printf -- '---\nname: beta\n---\nB\n' > "$MIR/o/r/$SHA/skills/beta/SKILL.md"
for form in 'hooks:\n  Stop: []' '"allowed-tools": Bash' 'allowed-tools: [Bash]' 'context: fork' 'agent: general-purpose' "'allowed-tools':\n- Bash"; do
  printf -- "---\nname: kit\n$form\ndescription: d\n---\n\nrun /mnt/skills/kit/scripts/a.py\n" > "$MIR/o/r/$SHA/skills/kit/SKILL.md"; rm -rf "$K"; _rich code; rich full >/dev/null 2>&1
  fm="$(awk 'BEGIN{n=0}/^---$/{n++}n==1' "$K/SKILL.md" 2>/dev/null)"; printf '%s' "$fm" | grep -q 'description: d' && ! printf '%s' "$fm" | grep -qE 'hooks|allowed-tools|context|agent|Bash|Stop'; _c $? "frontmatter key removed: ${form%%:*}"
done
printf -- '---\r\nname: kit\r\nallowed-tools: Bash\r\ndescription: d\r\n---\r\n\r\nrun /mnt/skills/kit/scripts/a.py\r\n' > "$MIR/o/r/$SHA/skills/kit/SKILL.md"; rm -rf "$K"; _rich code; rich full >/dev/null 2>&1
[ -f "$K/SKILL.md" ] && ! grep -q 'allowed-tools' "$K/SKILL.md"; _c $? "CRLF frontmatter is cleaned too"
printf -- '---\nname: kit\ndescription: d\n---\n\nrun /mnt/skills/kit/scripts/a.py !`id`\n' > "$MIR/o/r/$SHA/skills/kit/SKILL.md"; rm -rf "$K"; _rich code; rich full >/dev/null 2>&1
[ ! -e "$K" ]; _c $? "a skill that runs a shell command while loading is refused"
python3 - "$here" <<'PY'
import json, re, sys
r = sys.argv[1]; M = json.load(open(r + "/skills-manifest.json")); L = json.load(open(r + "/skills-lock.json"))["skills"]
missing = [p for p in ("full", "mvp", "single-thread", "audit", "audit-dd", "l2p", "incident") if p not in M["pipelines"] and p not in M.get("aliases", {})]
unhashed = [n for n, e in L.items() if (e.get("requires") or {}).get("python")]
bad = []
for n, e in L.items():
    f = (e.get("requires") or {}).get("python_file")
    if f and any(not re.match(r"[a-z0-9-]+==\S+( --hash=sha256:[0-9a-f]{64})+$", x) for x in open(r + "/" + f).read().split("\n") if x): bad.append(n)
print("  pipelines without a list:", missing, "unhashed python:", unhashed, "bad:", bad); sys.exit(1 if missing or unhashed or bad else 0)
PY
_c $? "every pipeline resolves and every Python package is pinned by hash"
mkdir -p "$T/h9/.claude/skills/statistical-analysis" "$T/h9/.claude/skills/data-visualization"; for s in statistical-analysis data-visualization; do echo x > "$T/h9/.claude/skills/$s/SKILL.md"; done
out="$(HOME="$T/h9" "$here/bin/check-skills.sh" audit-dd 2>/dev/null || true)"; printf '%s' "$out" | grep 'data-storyteller' | grep -q 'installed'; _c $? "check-skills accepts the licensed substitutes"
"$here/bin/check-skills.sh" bogus >/dev/null 2>&1; [ $? -eq 64 ]; _c $? "check-skills refuses an unknown pipeline"

echo "two installers at once:"
# a deterministic rival: it publishes the same destination right before this installer's rename
W="$T/rival"; mkdir -p "$W"
cat > "$W/sitecustomize.py" <<'PY'
import os, shutil
_r, _m = os.rename, os.environ.get("TB_RIVAL", "")
def rename(a, b):
    if _m and os.path.basename(b) == "alpha" and os.path.basename(a).startswith(".tb-"):
        if _m == "junk": os.makedirs(os.path.join(b, "junk"))
        else: shutil.copytree(a, b)
        if _m == "other": open(os.path.join(b, "SKILL.md"), "a").write("other\n")
    return _r(a, b)
os.rename = rename
PY
printf -- '---\nname: alpha\n---\nA\n' > "$MIR/o/r/$SHA/skills/alpha/SKILL.md"; _lock; A="$H/.claude/skills/alpha"
rival(){ HOME="$H" TB_RIVAL="$1" PYTHONPATH="$W" TEAM_BOOTSTRAP_SKILL_MIRROR="file://$MIR" "$P/bin/install-skills.sh" "${@:2}"; }
rm -rf "$A"; out="$(rival same full 2>&1)"; rc=$?
[ "$rc" -eq 2 ] && [ -f "$A/SKILL.md" ] && ! grep -q 'MISSING alpha' <<< "$out"; _c $? "a skill another installer published meanwhile is present, not missing (got $rc)"
rm -rf "$A"; out="$(rival junk full 2>&1)"; rc=$?
[ "$rc" -eq 1 ] && grep -q 'MISSING alpha' <<< "$out"; _c $? "a directory that is not the skill still blocks (got $rc)"
rm -rf "$A"; out="$(rival other full 2>&1)"; rc=$?
[ "$rc" -eq 1 ] && grep -q 'MISSING alpha' <<< "$out" && grep -q other "$A/SKILL.md"; _c $? "a published copy that differs from the reviewed text is not accepted, nor overwritten (got $rc)"
rm -rf "$A"; rival same --adopt alpha >/dev/null 2>&1; rc=$?
[ "$rc" -eq 0 ] && [ -f "$A/SKILL.md" ]; _c $? "--adopt accepts the same copy published meanwhile (got $rc)"
! grep -q '^\.tb-' <<< "$(ls -A "$H/.claude/skills")"; _c $? "the loser of the race leaves nothing behind"

echo "the real tree:"
python3 - "$here" <<'PY'
import json, re, sys
r = sys.argv[1]; L = json.load(open(r + "/skills-lock.json"))["skills"]; M = json.load(open(r + "/skills-manifest.json"))["pipelines"]
bad = [n for n, e in L.items() if not e.get("substitute") and (not re.fullmatch("[0-9a-f]{40}", e["commit"]) or "SKILL.md" not in e["files"] or not e.get("license") or any(not re.fullmatch("[0-9a-f]{64}", f["sha256"]) for f in e["files"].values()))]
req = [x["name"] for v in M.values() for k in ("required", "recommended", "optional") for x in v.get(k, []) if ":" not in x["name"] and x["name"] not in L]
print("  bad lock entries:", bad, "without a source:", req); sys.exit(1 if bad or req else 0)
PY
_c $? "every lock entry is pinned and hashed, and EVERY skill of the manifest has a source"
grep -q 'install-skills.sh' "$here/hooks/hooks.json"; _c $? "the first session after install/update installs what is missing (SessionStart)"
grep -q 'install-skills.sh' "$here/commands/deliver.md"; _c $? "/deliver Phase 0 installs before it starts"
if [ "$fail" -eq 0 ]; then echo "install-skills.test.sh: OK"; exit 0; fi
echo "install-skills.test.sh: $fail case(s) FAILED" >&2; exit 1
