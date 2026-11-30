#!/usr/bin/env bash
# check-third-party.sh — ADR-0026. Every third-party method a role is led by is PRESENT, PINNED and CONNECTED.
#
# WHY. A plugin agent whose `skills:` names a skill that is not there starts WITHOUT it and reports nothing
# (measured on Claude Code 2.1.326). So the skills ship inside the plugin (skills/<name>, installed with it)
# and this gate proves, for each entry of third-party/manifest.json:
#   kind=skill  skills/<name> equals the reviewed original (declared `omit` lines excepted, original kept in
#               third-party/<name>/), carries its licence, and each role names team-bootstrap:<name> — an
#               agent also preloads it through `skills:`;
#   kind=agent  an upstream AGENT text, embedded in the role between markers, equals the original.
# Plus: no unlisted file or skill directory, and plugin.json still loads the root SKILL.md (a bare skills/
# directory makes the host drop it).
#
# Usage: check-third-party.sh [dir] · --write [dir] (regenerate generated text) · --self-test
# Exit:  0 OK / not applicable · 1 missing, drifted or unconnected · 64 bad usage
set -uo pipefail

_run() { # $1 = check|write  $2 = root
  python3 - "$1" "$2" <<'PY'
import hashlib, json, os, re, sys
mode, root = sys.argv[1], sys.argv[2]
P = lambda *a: os.path.join(root, *a)
rd = lambda p: open(p, encoding="utf-8").read()
man = json.load(open(P("third-party", "manifest.json"), encoding="utf-8"))
errs, embedded, n_roles = [], {}, set()

def role_file(role):
    for rel in (f"agents/{role}.md", f"references/roles/{role}.md"):
        if os.path.isfile(P(rel)): return rel

def omit(e, t):
    lines = t.split("\n")
    for prefix in e.get("omit", []):
        hit = [l for l in lines if l.startswith(prefix)]
        if len(hit) != 1: errs.append(f"{e['name']}: omit prefix matches {len(hit)} lines, expected 1: {prefix!r}")
        lines = [l for l in lines if not l.startswith(prefix)]
    return "\n".join(lines)

def modified_notice(e, t):
    note = f"\n<!-- Modified by team-bootstrap: {len(e['omit'])} line(s) omitted, see third-party/manifest.json. -->\n"
    return re.sub(r"\A(---\n.*?\n---\n)", lambda m: m.group(1) + note, t, count=1, flags=re.S)

def walk(d):
    for base, _, files in os.walk(d):
        for fn in files: yield os.path.relpath(os.path.join(base, fn), d)

def hashed(d, files, label):
    for fn, want in sorted(files.items()):
        if os.path.isabs(fn) or ".." in fn.split("/"): errs.append(f"{label}: path not allowed in the manifest: {fn}"); continue
        p = os.path.join(d, fn)
        if not os.path.isfile(p): errs.append(f"{label}/{fn}: missing")
        elif hashlib.sha256(open(p, "rb").read()).hexdigest() != want: errs.append(f"{label}/{fn}: hash differs from the reviewed original")

skills = set()
for e in man["methods"]:
    name, files = e["name"], dict(e["sha256"])
    if not re.fullmatch(r"[0-9a-f]{40}", e["commit"]): errs.append(f"{name}: commit is not 40 hex")
    if not any(f.startswith("LICENSE") for f in files): errs.append(f"{name}: no licence in the manifest")
    if e["kind"] == "skill":
        skills.add(name); d = P("skills", name); shipped = dict(files)
        if e.get("omit"):
            orig = P("third-party", name, "SKILL.upstream.txt")
            hashed(P("third-party", name), {"SKILL.upstream.txt": shipped.pop("SKILL.md")}, f"third-party/{name}")
            if os.path.isfile(orig):
                want = modified_notice(e, omit(e, rd(orig))); out = os.path.join(d, "SKILL.md")
                if mode == "write": os.makedirs(d, exist_ok=True); open(out, "w", encoding="utf-8").write(want)
                if not os.path.isfile(out): errs.append(f"skills/{name}/SKILL.md: missing")
                elif rd(out) != want: errs.append(f"skills/{name}/SKILL.md: differs from the original minus the declared omissions")
        hashed(d, shipped, f"skills/{name}")
        sk = os.path.join(d, "SKILL.md")
        if os.path.isfile(sk):
            t = rd(sk); fm = re.match(r"---\r?\n(.*?)\r?\n---", t, re.S)
            keys = set(re.findall(r"""(?m)^["']?([A-Za-z0-9_-]+)["']?[ \t]*:""", fm.group(1))) if fm else set()
            extra = keys - {"name", "description", "license", "metadata", "version", "argument-hint", "compatibility", "homepage", "when_to_use"}
            if not fm or extra: errs.append(f"skills/{name}/SKILL.md: frontmatter may not carry {sorted(extra) or 'nothing'}")
            if re.search(r"(?m)(?:^|[ \t])!`", t): errs.append(f"skills/{name}/SKILL.md: runs a shell command while loading")
        for fn in walk(d):
            if fn not in files: errs.append(f"skills/{name}/{fn}: file is not in the manifest")
    else:
        d = P("third-party", name); hashed(d, files, f"third-party/{name}")
        for fn in walk(d):
            if fn not in files: errs.append(f"third-party/{name}/{fn}: file is not in the manifest")
    for role in e["roles"]:
        rel = role_file(role)
        if not rel: errs.append(f"{name}: role {role} has no file"); continue
        n_roles.add(role); src = rd(P(rel))
        if "## Method precedence" not in src: errs.append(f"{rel}: no '## Method precedence' section")
        if e["kind"] == "skill":
            if f"team-bootstrap:{name}" not in src: errs.append(f"{rel}: does not name team-bootstrap:{name}")
            if rel.startswith("agents/"):
                fm = src.split("\n---\n", 1)[0]
                if f"\n  - team-bootstrap:{name}" not in fm: errs.append(f"{rel}: does not preload team-bootstrap:{name} (skills:)")
            continue
        embedded.setdefault(rel, set()).add(name)
        up = P("third-party", name, "AGENT.upstream.txt")
        if not os.path.isfile(up): continue
        body = re.sub(r"\A---\n.*?\n---\n", "", rd(up), count=1, flags=re.S).strip("\n") + "\n"
        want = f"<!-- BEGIN third-party:{name}@{e['commit']} -->\n{omit(e, body)}<!-- END third-party:{name} -->\n"
        pat = re.compile(r"<!-- BEGIN third-party:%s@[0-9a-f]{40} -->\n.*?<!-- END third-party:%s -->\n" % (name, name), re.S)
        found = pat.findall(src)
        if len(found) != 1: errs.append(f"{rel}: expected one block for {name}, found {len(found)}")
        elif found[0] != want:
            if mode == "write": open(P(rel), "w", encoding="utf-8").write(pat.sub(lambda _: want, src))
            else: errs.append(f"{rel}: the {name} block differs from the pinned original")
for base in ("agents", os.path.join("references", "roles")):
    for fn in sorted(os.listdir(P(base))) if os.path.isdir(P(base)) else []:
        if fn.endswith(".md"):
            rel = os.path.join(base, fn)
            for m in re.finditer(r"<!-- BEGIN third-party:([a-z0-9-]+)@", rd(P(rel))):
                if m.group(1) not in embedded.get(rel, set()): errs.append(f"{rel}: block {m.group(1)} is not in the manifest")
if os.path.isdir(P("skills")):
    for x in sorted(os.listdir(P("skills"))):
        if os.path.isdir(P("skills", x)) and x not in skills: errs.append(f"skills/{x}: not in the manifest")
if skills and os.path.isfile(P("SKILL.md")):
    try: listed = json.load(open(P(".claude-plugin", "plugin.json"), encoding="utf-8")).get("skills") or []
    except Exception: listed = []
    if "./" not in listed: errs.append("plugin.json: `skills` must list \"./\" or the host drops the root SKILL.md")
for x in errs: print("  " + x, file=sys.stderr)
print(f"{len(skills)} shipped skill(s), {len(man['methods']) - len(skills)} embedded agent text(s), {len(n_roles)} role(s)")
sys.exit(1 if errs else 0)
PY
}

if [ "${1:-}" = "--self-test" ]; then
  fail=0
  _c(){ if [ "$1" = "$2" ]; then printf '  PASS %s\n' "$3"; else printf '  FAIL %s (got [%s] want [%s])\n' "$3" "$1" "$2" >&2; fail=$((fail+1)); fi; }
  T="$(mktemp -d)"; A40="$(printf 'a%.0s' $(seq 40))"
  mk() {
    rm -rf "$T/r"; mkdir -p "$T/r/agents" "$T/r/.claude-plugin" "$T/r/skills/s1" "$T/r/third-party/s1" "$T/r/third-party/g1"
    printf 'root\n' > "$T/r/SKILL.md"; printf '{"skills":["./"]}\n' > "$T/r/.claude-plugin/plugin.json"
    printf -- '---\nname: s1\n---\n\nKeep.\n- Drop this rule\n' > "$T/r/third-party/s1/SKILL.upstream.txt"; printf 'MIT\n' > "$T/r/skills/s1/LICENSE"
    printf -- '---\nname: g1\n---\n\nAgent text.\n' > "$T/r/third-party/g1/AGENT.upstream.txt"; printf 'MIT\n' > "$T/r/third-party/g1/LICENSE"
    python3 - "$T/r" "$A40" <<'PY'
import hashlib, json, sys
r, c = sys.argv[1:3]
h = lambda p: hashlib.sha256(open(r + "/" + p, "rb").read()).hexdigest()
json.dump({"methods": [
 {"kind": "skill", "name": "s1", "commit": c, "roles": ["r1"], "omit": ["- Drop"], "sha256": {"SKILL.md": h("third-party/s1/SKILL.upstream.txt"), "LICENSE": h("skills/s1/LICENSE")}},
 {"kind": "agent", "name": "g1", "commit": c, "roles": ["r2"], "sha256": {"AGENT.upstream.txt": h("third-party/g1/AGENT.upstream.txt"), "LICENSE": h("third-party/g1/LICENSE")}}]}, open(r + "/third-party/manifest.json", "w"))
PY
    printf -- '---\nname: r1\nskills:\n  - team-bootstrap:s1\n---\n## Method precedence\nteam-bootstrap:s1\n' > "$T/r/agents/r1.md"
    printf -- '---\nname: r2\n---\n## Method precedence\n<!-- BEGIN third-party:g1@%s -->\n<!-- END third-party:g1 -->\n' "$A40" > "$T/r/agents/r2.md"
    _run write "$T/r" >/dev/null 2>&1 || true
  }
  rc(){ _run check "$T/r" >/dev/null 2>&1; echo $?; }
  ed(){ sed -i.bak "$1" "$T/r/$2"; rm -f "$T/r/$2.bak"; }
  mk; _c "$(rc)" 0 "a faithful tree passes"
  _c "$(grep -c 'Drop this rule' "$T/r/skills/s1/SKILL.md")" 0 "a declared omission is dropped from the shipped skill"
  _c "$(grep -c 'Modified by team-bootstrap' "$T/r/skills/s1/SKILL.md")" 1 "a modified skill says so"
  mk; rm "$T/r/skills/s1/SKILL.md"; _c "$(rc)" 1 "a missing skill is caught"
  mk; printf 'x\n' >> "$T/r/skills/s1/SKILL.md"; _c "$(rc)" 1 "an edited skill is caught"
  mk; rm "$T/r/skills/s1/LICENSE"; _c "$(rc)" 1 "a missing licence is caught"
  mk; printf 'x\n' > "$T/r/skills/s1/extra.sh"; _c "$(rc)" 1 "an unlisted file is caught"
  mk; printf 'x\n' > "$T/out.txt"; python3 - "$T/r/third-party/manifest.json" "$T/out.txt" <<'PY'
import hashlib, json, sys
p, o = sys.argv[1:3]; d = json.load(open(p)); d["methods"][0]["sha256"]["../../../out.txt"] = hashlib.sha256(open(o, "rb").read()).hexdigest(); json.dump(d, open(p, "w"))
PY
  _c "$(rc)" 1 "a manifest path that leaves the directory is caught"
  mk; printf -- '---\nname: s1\nallowed-tools: Bash\n---\n\nKeep.\n- Drop this rule\n' > "$T/r/third-party/s1/SKILL.upstream.txt"; python3 - "$T/r" <<'PY'
import hashlib, json, sys
r = sys.argv[1]; p = r + "/third-party/manifest.json"; d = json.load(open(p)); d["methods"][0]["sha256"]["SKILL.md"] = hashlib.sha256(open(r + "/third-party/s1/SKILL.upstream.txt", "rb").read()).hexdigest(); json.dump(d, open(p, "w"))
PY
  _run write "$T/r" >/dev/null 2>&1; _c "$(rc)" 1 "a shipped skill that grants itself tools is caught"
  mk; mkdir -p "$T/r/skills/stray"; _c "$(rc)" 1 "an unlisted skill directory is caught"
  mk; ed '/^  - team-bootstrap:s1/d' agents/r1.md; _c "$(rc)" 1 "an agent that does not preload its skill is caught"
  mk; printf -- '---\nname: r1\nskills:\n  - team-bootstrap:s1\n---\nno section\n' > "$T/r/agents/r1.md"; _c "$(rc)" 1 "a role without the precedence section is caught"
  mk; printf '{}\n' > "$T/r/.claude-plugin/plugin.json"; _c "$(rc)" 1 "dropping the root skill is caught"
  mk; ed 's/Agent text/Changed text/' agents/r2.md; _c "$(rc)" 1 "an edited embedded block is caught"
  mk; ed 's/third-party:g1/third-party:g2/' agents/r2.md; _c "$(rc)" 1 "an unmapped block is caught"
  rm -rf "$T"
  [ "$fail" -eq 0 ] && { echo "check-third-party --self-test: OK"; exit 0; }
  echo "check-third-party --self-test: $fail case(s) FAILED" >&2; exit 1
fi

mode=check
if [ "${1:-}" = "--write" ]; then mode=write; shift; fi
case "${1:-}" in -*) echo "usage: check-third-party.sh [--write] [project-dir] | --self-test" >&2; exit 64 ;; esac
root="${1:-.}"
[ -f "$root/third-party/manifest.json" ] || { echo "check-third-party: '$root' vendors no third-party methods — not applicable."; exit 0; }
command -v python3 >/dev/null 2>&1 || { echo "check-third-party: python3 is missing — this gate cannot verify and does not pass." >&2; exit 1; }
out="$(_run "$mode" "$root")" || { echo "check-third-party: FAIL — a role's method is missing, drifted or not connected (see above)." >&2; exit 1; }
echo "check-third-party: OK — $out match the pinned originals."
