#!/usr/bin/env bash
# install-skills.sh — a skill a role needs is INSTALLED when it is missing, not silently skipped (ADR-0026).
#
# Two groups:
#   * the skills that LEAD roles ship inside the plugin (skills/<name>) and are installed with it. This script
#     verifies them (check-third-party.sh); a broken copy is reported, never papered over.
#   * the other skills of skills-manifest.json are fetched into ~/.claude/skills from skills-lock.json: an exact
#     commit, an exact file list, a SHA-256 per file.
#
# SAFETY. Text files, plus scripts that were read and put on the entry's `code` list. Frontmatter is reduced to
# an allowlist (no allowed-tools, hooks, context, agent), load-time shell commands are refused; declared `edits` (paths of another runtime, say) must still apply. Every file is verified in a temporary directory before
# anything is moved into place, so a failed or tampered download installs nothing. An existing skill is never
# touched. A skill with no pinned source is NAMED. Kill-switch: TEAM_BOOTSTRAP_SKILL_INSTALL=off (report only).
#
# An entry without a licence is never copied: its licensed `substitute` skills are installed instead.
#
# Usage: install-skills.sh [--dry-run|--session|--doctor] [pipeline ...] | --adopt <skill>...   (default: every pipeline) · --self-test
#   --doctor   per skill: ready, or what it still needs (a key, an account file) — installs nothing
#   --adopt    replace a hand-installed copy with the pinned one; the old entry is moved to ~/.claude/skills-replaced
#   --session  the SessionStart form: quiet when nothing is missing, one attempt per plugin version, always exit 0
# Exit:  0 nothing missing · 1 a required or shipped skill is missing/broken, or a download was not the reviewed
#        text · 2 only recommended/optional ones missing · 64 bad usage or unknown pipeline
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"; plugin="$(cd "$here/.." && pwd)"

if [ "${1:-}" = "--self-test" ]; then
  # The behavioural proof is tests/install-skills.test.sh (hermetic mirror). Here: usage and the fail-closed edge.
  T="$(mktemp -d)"; mkdir -p "$T/bin"; cp "$0" "$T/bin/"; f=0
  HOME="$T" "$T/bin/$(basename "$0")" full >/dev/null 2>&1; [ $? -eq 1 ] || { echo "  FAIL no manifest must not pass" >&2; f=1; }
  HOME="$T" "$T/bin/$(basename "$0")" --nope >/dev/null 2>&1; [ $? -eq 64 ] || { echo "  FAIL unknown flag must be 64" >&2; f=1; }
  rm -rf "$T"; [ "$f" -eq 0 ] && { echo "install-skills --self-test: OK"; exit 0; }; exit 1
fi

mode=install
case "${1:-}" in
  --dry-run) mode=dry; shift ;;
  --doctor) mode=doctor; shift ;;
  --adopt) mode=adopt; shift; [ $# -gt 0 ] || { echo "usage: install-skills.sh --adopt <skill> [skill ...]" >&2; exit 64; } ;;
  --session) mode=session; shift; cat >/dev/null 2>&1 || true ;;
  -*) echo "usage: install-skills.sh [--dry-run|--session|--doctor] [pipeline ...] | --self-test" >&2; exit 64 ;;
esac
[ "${TEAM_BOOTSTRAP_SKILL_INSTALL:-on}" = "off" ] && [ "$mode" != "dry" ] && [ "$mode" != "doctor" ] && mode="${mode}-off"
[ "$mode" = "session-off" ] && exit 0
command -v python3 >/dev/null 2>&1 || { echo "install-skills: python3 is missing — skills cannot be verified or installed." >&2; [ "$mode" = session ] && exit 0; exit 1; }

shipped=0
if [ -f "$plugin/third-party/manifest.json" ]; then
  why="$("$here/check-third-party.sh" "$plugin" 2>&1 >/dev/null)" || { shipped=1
    printf 'install-skills: the skills shipped with the plugin are broken — reinstall or update the plugin:\n%s\n' "$why" >&2; }
fi

python3 - "$mode" "$plugin" "$shipped" "$@" <<'PY'
import hashlib, json, os, re, shutil, sys, tempfile, urllib.request
mode, plugin, shipped, want = sys.argv[1], sys.argv[2], sys.argv[3] == "1", sys.argv[4:]
P = lambda *a: os.path.join(plugin, *a)
dest = os.path.join(os.path.expanduser("~"), ".claude", "skills")
mirror = os.environ.get("TEAM_BOOTSTRAP_SKILL_MIRROR", "https://raw.githubusercontent.com").rstrip("/")
session = mode == "session"
def out(code):
    sys.exit(0 if session else code)
try:
    doc = json.load(open(P("skills-manifest.json"), encoding="utf-8"))
    man, alias = doc["pipelines"], doc.get("aliases", {})
    lock = json.load(open(P("skills-lock.json"), encoding="utf-8"))["skills"]
except Exception as x:
    print(f"install-skills: cannot read the manifest or the lock: {x}", file=sys.stderr); out(1)
# `auto` is /deliver's own word for "the harness has not sized the run yet": everything
want = [] if "auto" in want else [alias.get(w, w) for w in want]
if mode != "adopt":
    bad = [w for w in want if w not in man]
    if bad:
        print(f"install-skills: unknown pipeline: {', '.join(bad)} (known: {', '.join(sorted(set(man) | set(alias)))}, auto)", file=sys.stderr); out(64)
tier = {}
rank = {"required": 0, "recommended": 1, "optional": 2}
for name, pl in man.items():
    if want and mode != "adopt" and name not in want: continue
    for t in rank:
        for s in pl.get(t, []):
            if rank[t] < rank.get(tier.get(s["name"]), 9): tier[s["name"]] = t
# names with a namespace come from another plugin or the account; they are not ours to install
here = lambda n: os.path.isfile(os.path.join(dest, n, "SKILL.md"))
# a name is satisfied by itself or, for an entry that may not be copied, by every one of its substitutes
subs = lambda n: (lock.get(n) or {}).get("substitute") or []
satisfied = lambda n: here(n) or (bool(subs(n)) and all(here(s) for s in subs(n)))
def needs(n):
    q = (lock.get(n) or {}).get("requires") or {}
    e = lock.get(n) or {}
    out = []
    # a copy this script did not install lacks the runner and the edits the entry declares
    if here(n) and (e.get("code") or e.get("edits")) and not os.path.isfile(os.path.join(dest, n, ".team-bootstrap-source")):
        out.append(f"a working copy: the installed one was not adapted for this host, run install-skills.sh --adopt {n}")
    out += [f"environment variable {v}" for v in q.get("env", []) if not os.environ.get(v)]
    out += [f"file {f}" for f in q.get("file", []) if not os.path.exists(os.path.expanduser(f))]
    key = [x for x in out if x.startswith(("environment", "file "))]
    return out + ([q["note"]] if key and q.get("note") else [])
if mode == "doctor":
    for n in sorted(x for x in tier if ":" not in x):
        w = [] if satisfied(n) else ["not installed"]
        w += needs(n)
        print(f"{'needs' if w else 'ready':6s} {n}" + (": " + "; ".join(w) if w else ""))
    sys.exit(0)
missing = []
for n in sorted(tier):
    if ":" in n or satisfied(n): continue
    for s in (subs(n) or [n]):
        if not here(s) and s not in missing:
            missing.append(s)
            if s != n: tier.setdefault(s, tier[n])
if not missing and mode != "adopt":
    if not session: print("install-skills: every skill the manifest names is present.")
    out(1 if shipped else 0)

stamp = None
if session:
    data = os.environ.get("CLAUDE_PLUGIN_DATA")
    if data:
        try: ver = json.load(open(P(".claude-plugin", "plugin.json"), encoding="utf-8")).get("version", "0")
        except Exception: ver = "0"
        stamp = os.path.join(data, "skills-attempted-" + re.sub(r"[^0-9A-Za-z.-]", "", ver))
        if os.path.exists(stamp): out(0)

class Tampered(ValueError): pass
if not mirror.startswith(("https://", "file://")):
    print("install-skills: TEAM_BOOTSTRAP_SKILL_MIRROR must be https:// or file://", file=sys.stderr); out(64)

def fetch(entry, path):
    url = f"{mirror}/{entry['repo']}/{entry['commit']}/{path}"
    with urllib.request.urlopen(url, timeout=20) as r: return r.read(2_000_000)

KEEP = {"name", "description", "license", "metadata", "version", "argument-hint", "compatibility", "homepage", "when_to_use"}
def clean_frontmatter(fm):
    # an allowlist: every other top-level key (allowed-tools, hooks, context, agent, ... in any quoting) is dropped
    keep, kept = False, []
    for line in fm.split("\n"):
        m = re.match(r"""["']?([A-Za-z0-9_-]+)["']?[ \t]*:""", line)
        if m: keep = m.group(1) in KEEP
        elif line and not line[0].isspace() and not line.startswith(("-", "#")): keep = False
        if keep: kept.append(line)
    return "\n".join(kept)

def adapt(entry, rel, b):
    t = o = b.decode("utf-8").replace("\r\n", "\n")
    if re.search(r"(?m)(?:^|[ \t])!`", t): raise ValueError(f"{rel} runs a shell command while loading")
    for old, new in entry.get("edits", {}).get(rel, []):
        if old not in t: raise ValueError(f"declared edit no longer applies in {rel}: {old[:40]!r}")
        t = t.replace(old, new)
    if rel == "SKILL.md":
        m = re.match(r"---\n(.*?)\n---\n", t, re.S)
        if not m: raise ValueError("SKILL.md has no frontmatter")
        t = "---\n" + clean_frontmatter(m.group(1)) + "\n---\n" + t[m.end():]
        if t != o or entry.get("notice"):
            m = re.match(r"---\n.*?\n---\n", t, re.S); k = m.end() if m else 0
            t = t[:k] + "\n> Modified by team-bootstrap (see skills-lock.json). " + entry.get("notice", "") + "\n" + t[k:]
    return t.encode("utf-8")

def same_tree(a, b):
    # every file we would have written must be there with the same bytes
    for base, _, files in os.walk(a):
        for f in files:
            p = os.path.join(base, f); q = os.path.join(b, os.path.relpath(p, a))
            if os.path.islink(q) or not os.path.isfile(q) or open(p, "rb").read() != open(q, "rb").read(): return False
    return True

def install(name, entry):
    if not re.fullmatch(r"[a-z0-9][a-z0-9-]*", name) or not re.fullmatch(r"[0-9a-f]{40}", entry["commit"]): raise ValueError("bad lock entry")
    for rel in entry["files"]:
        if os.path.isabs(rel) or ".." in rel.split("/") or not re.fullmatch(r"[A-Za-z0-9._/-]+", rel) or not (rel.endswith((".md", ".txt")) or rel.startswith("LICENSE") or rel in entry.get("code", [])):
            raise ValueError(f"lock file entry not allowed: {rel}")
    os.makedirs(dest, exist_ok=True)
    tmp = tempfile.mkdtemp(prefix=".tb-", dir=dest)
    try:
        for rel, f in entry["files"].items():
            b = fetch(entry, f["path"])
            if hashlib.sha256(b).hexdigest() != f["sha256"]: raise Tampered(f"hash mismatch: {rel}")
            if rel.endswith(".md"): b = adapt(entry, rel, b)
            p = os.path.join(tmp, rel); os.makedirs(os.path.dirname(p), exist_ok=True); open(p, "wb").write(b)
        if entry.get("code"):
            run = os.path.join(tmp, "run.sh"); shutil.copyfile(P("bin", "skill-run.sh"), run); os.chmod(run, 0o755)
            q = entry.get("requires") or {}
            pins = open(P(q["python_file"]), encoding="utf-8").read() if q.get("python_file") else "".join(x + "\n" for x in q.get("python", []))
            open(os.path.join(tmp, ".team-bootstrap-requires"), "w").write(pins)
        open(os.path.join(tmp, ".team-bootstrap-source"), "w").write(f"{entry['repo']}@{entry['commit']}\n")
        os.chmod(tmp, 0o755)
        try: os.rename(tmp, os.path.join(dest, name))
        except OSError:
            # another installer may have published it first; only the same reviewed bytes count as installed
            if not same_tree(tmp, os.path.join(dest, name)): raise
            shutil.rmtree(tmp, ignore_errors=True)
    except BaseException:
        shutil.rmtree(tmp, ignore_errors=True); raise

if mode == "adopt":
    import time
    for n in want:
        e = lock.get(n)
        if not e or not e.get("license"): print(f"install-skills: no pinned, licensed source for {n}", file=sys.stderr); sys.exit(1)
        cur, kept = os.path.join(dest, n), None
        if os.path.lexists(cur):
            kept = os.path.join(os.path.dirname(dest), "skills-replaced", f"{n}-{time.strftime('%Y%m%d%H%M%S')}")
            os.makedirs(os.path.dirname(kept), exist_ok=True); os.rename(cur, kept)
        try: install(n, e)
        except Exception as x:
            if kept: os.rename(kept, cur)
            print(f"install-skills: {n} not replaced: {x}", file=sys.stderr); sys.exit(1)
        print(f"adopted {n} from {e['repo']}@{e['commit'][:12]}" + (f"; the old entry is in {kept}" if kept else ""))
    sys.exit(0)

left, done, tampered = [], [], False
for n in missing:
    e = lock.get(n)
    if not e or not e.get("license"): left.append((n, "no pinned source — install it yourself or remove it from the manifest")); continue
    src = f"{e['repo']}@{e['commit'][:12]} ({e['license']})"
    if mode == "dry": print(f"would install {n} [{tier[n]}] from {src}"); left.append((n, "dry run")); continue
    if mode.endswith("-off"): left.append((n, "installation is switched off (TEAM_BOOTSTRAP_SKILL_INSTALL=off)")); continue
    try: install(n, e); done.append(f"{n} from {src}")
    except Tampered as x: tampered = True; left.append((n, f"not installed: {x} — the download is not the reviewed text"))
    except Exception as x: left.append((n, f"not installed: {x}"))
for d in done:
    print("installed " + d)
    w = needs(d.split(" ")[0])
    if w: print(f"  needs: {'; '.join(w)}")
for n, why in left: print(f"MISSING {n} [{tier[n]}]: {why}", file=sys.stdout if session else sys.stderr)
if stamp and not any("not installed" in w for _, w in left):
    try: os.makedirs(os.path.dirname(stamp), exist_ok=True); open(stamp, "w").close()
    except OSError: pass
if shipped or tampered or any(tier[n] == "required" for n, _ in left): out(1)
out(2 if left else 0)
PY
