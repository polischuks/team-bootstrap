#!/usr/bin/env bash
# skill-run.sh — run a script of an installed skill in a private Python environment (ADR-0026).
# install-skills.sh copies this file into a skill as run.sh, so it must not depend on the plugin at run time.
# The environment is created on the FIRST run (never at install): exact versions and hashes from .team-bootstrap-requires,
# transitive packages included, wheels only (no package build code runs), outside the project and outside the system Python.
# Usage: run.sh <script inside the skill> [args...]      Exit: the script's · 64 bad path · 69 cannot prepare
set -uo pipefail
if [ "${1:-}" = "--self-test" ]; then
  T="$(mktemp -d)"; mkdir -p "$T/s/scripts"; cp "$0" "$T/s/run.sh"; printf 'import sys\nprint("ok", *sys.argv[1:])\n' > "$T/s/scripts/a.py"; f=0
  [ "$(HOME="$T" "$T/s/run.sh" scripts/a.py x)" = "ok x" ] || f=1
  HOME="$T" "$T/s/run.sh" ../x.py >/dev/null 2>&1; [ $? -eq 64 ] || f=1
  HOME="$T" "$T/s/run.sh" scripts/none.py >/dev/null 2>&1; [ $? -eq 64 ] || f=1
  rm -rf "$T"; [ "$f" -eq 0 ] && { echo "skill-run --self-test: OK"; exit 0; }; echo "skill-run --self-test: FAILED" >&2; exit 1
fi
dir="$(cd "$(dirname "$0")" && pwd -P)"; rel="${1:-}"; [ $# -gt 0 ] && shift
case "$rel" in ''|/*|*..*) echo "run.sh: give a script inside the skill, e.g. scripts/main.py" >&2; exit 64 ;; esac
[ -f "$dir/$rel" ] || { echo "run.sh: no such script in this skill: $rel" >&2; exit 64; }
req="$dir/.team-bootstrap-requires"
[ -s "$req" ] || exec python3 "$dir/$rel" "$@"
key="$(cksum < "$req" | cut -d' ' -f1)"
venv="${TEAM_BOOTSTRAP_VENV_DIR:-$HOME/.cache/team-bootstrap}/$(basename "$dir")-$key"
if [ ! -f "$venv/.ready" ]; then
  py=""; for c in python3.13 python3.12 python3.11 python3.14 python3; do
    command -v "$c" >/dev/null 2>&1 && "$c" -c 'import sys;sys.exit(sys.version_info<(3,10))' 2>/dev/null && { py="$c"; break; }; done
  [ -n "$py" ] || { echo "run.sh: Python 3.10+ is needed" >&2; exit 69; }
  echo "run.sh: preparing a private environment in $venv" >&2
  { "$py" -m venv "$venv" && "$venv/bin/pip" install -q --disable-pip-version-check --only-binary=:all: --no-deps --require-hashes \
      --index-url https://pypi.org/simple -r "$req"; } >&2 \
    || { echo "run.sh: could not prepare the environment ($(tr '\n' ' ' < "$req"))" >&2; exit 69; }
  : > "$venv/.ready"
fi
exec "$venv/bin/python" "$dir/$rel" "$@"
