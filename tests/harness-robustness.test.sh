#!/usr/bin/env bash
# harness-robustness.test.sh — behavioural spec for the harness-robustness milestone.
# Milestone thesis: a gate must fail on a REAL problem, never on its own infra fragility.
# Each WS ships a PAIRED assertion: the real problem still blocks + the fragility no longer does.
set -uo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
# Fail count lives in a FILE, not a var: assertions run inside `( … )` subshells (to isolate
# cd / set -f / unset), and a subshell cannot mutate a parent var. A file survives the subshell.
FAILF="$(mktemp)"; printf '0' > "$FAILF"
_chk() { # _chk ACTUAL EXPECTED MSG
  if [ "$1" = "$2" ]; then printf '  PASS %s\n' "$3"
  else printf '  FAIL %s (got [%s] want [%s])\n' "$3" "$1" "$2"
       printf '%s' "$(( $(cat "$FAILF") + 1 ))" > "$FAILF"; fi
}

# ---------------------------------------------------------------------------
# WS-1 — glob-free marker/ledger resolution (P0). resolve_marker/resolve_ledger
# must not depend on shell pathname expansion, so a caller under `set -f` (noglob)
# — as delivery-stop-hook.sh:157 legitimately is around its untrusted closed_ids
# loop — cannot blind them. Root of the most expensive false-block loop.
# ---------------------------------------------------------------------------
ws1() {
  local T; T="$(mktemp -d)"
  ( cd "$T" || exit 1
    mkdir -p .runs/run-a .runs/run-b
    printf '{"run":"run-a","intends_code":true}\n' > .runs/run-a/RUN
    printf '{"id":"B1","kind":"code","status":"announced"}\n' > .runs/run-a/batches.jsonl
    printf '{"run":"run-b","intends_code":true}\n' > .runs/run-b/RUN
    printf '{"id":"B9","kind":"code","status":"announced"}\n' > .runs/run-b/batches.jsonl
    # run-b is NEWER — recency must pick it. Audit 2026-08: write order alone does NOT establish that.
    # On a filesystem with coarse mtime granularity (overlayfs, some CI volumes) both files land on the
    # same timestamp, `ls -t` ties, and the tie breaks lexicographically → run-a wins and AC-1e goes red
    # for a reason that has nothing to do with the code. Stamp the two runs a full day apart instead:
    # `touch -t` is POSIX (works on BSD and GNU touch alike) and is immune to timestamp granularity.
    touch -t 202001010000 .runs/run-a/RUN .runs/run-a/batches.jsonl
    touch -t 202001020000 .runs/run-b/RUN .runs/run-b/batches.jsonl
    . "$here/bin/delivery-lib.sh"

    # AC-1d/AC-1a — under set -f, env UNSET, resolve_marker must still resolve (NOT empty).
    unset TEAM_BOOTSTRAP_RUN
    set -f
    local m; m="$(resolve_marker)"
    set +f
    _chk "$([ -n "$m" ] && echo nonempty || echo empty)" "nonempty" \
      "AC-1a/1d resolve_marker non-empty under set -f, env unset"

    # AC-1e — recency: must return the NEWEST run's marker (run-b), not directory order.
    set -f; m="$(resolve_marker)"; set +f
    _chk "$(basename "$(dirname "$m")")" "run-b" \
      "AC-1e resolve_marker picks newest-by-mtime under set -f (not dir order)"

    # resolve_ledger parallel property under set -f.
    set -f; local l; l="$(resolve_ledger)"; set +f
    _chk "$(basename "$(dirname "$l")")" "run-b" \
      "AC-1a resolve_ledger glob-free + newest under set -f"

    # AC-1c — TEAM_BOOTSTRAP_RUN pin still works (regression), even under set -f.
    set -f; m="$(TEAM_BOOTSTRAP_RUN=run-a resolve_marker)"; set +f
    _chk "$(basename "$(dirname "$m")")" "run-a" \
      "AC-1c TEAM_BOOTSTRAP_RUN pin honoured under set -f"
  )
  rm -rf "$T"
}

# AC-1f — delivery-lib.sh is SOURCED by every gate; its own --self-test block (if any)
# must be guarded [ "${BASH_SOURCE[0]}" = "$0" ] so a gate's own `check-X.sh --self-test`
# (which sets $1=--self-test, inherited on source) does not trip the lib's self-test and
# exit the parent. Proxy: sourcing delivery-lib with $1=--self-test must NOT exit non-zero
# or emit a self-test banner.
ws1_selftest_guard() {
  local out rc
  out="$(bash -c 'set -- --self-test; . "'"$here"'/bin/delivery-lib.sh"; echo LIB_SOURCED_OK' 2>&1)"; rc=$?
  _chk "$rc" "0" "AC-1f sourcing delivery-lib with \$1=--self-test does not exit the parent"
  _chk "$(printf '%s' "$out" | grep -c 'LIB_SOURCED_OK')" "1" \
    "AC-1f delivery-lib self-test block is guarded (source reaches the caller)"
}

echo "WS-1 — glob-free marker/ledger resolution (AC-1a/1c/1d/1e/1f):"
ws1
ws1_selftest_guard

# ---------------------------------------------------------------------------
# WS-2 — Stop-hook de-dup that ALWAYS preserves exit 2 (T021). The retro's token
# sink was a REPEATED block re-emitting the full explanation every Stop (each re-reads
# the whole context). De-dup: fingerprint the block (run + condition + ledger content-
# hash); an identical repeat emits ONE terse line but STILL exits 2. Never block→allow;
# any ledger-content change re-fires the full block.
# ---------------------------------------------------------------------------
ws2_dedup() {
  local T; T="$(mktemp -d)"
  ( cd "$T" || exit 1
    git init -q; git config user.email a@b.c; git config user.name t
    git commit -q --allow-empty -m base; local BASE; BASE="$(git rev-parse HEAD)"
    printf 'x\n' > code.js; git add -A; git commit -q -m work   # code since baseline
    mkdir -p .runs/r
    printf '{"run":"r","pipeline":"full","source":"harness","intends_code":true,"baseline_sha":"%s"}\n' "$BASE" > .runs/r/RUN
    printf '{"id":"B1","kind":"code","status":"announced"}\n' > .runs/r/batches.jsonl   # unclosed → blocks

    local o1 rc1 o2 rc2 o3 rc3
    o1="$(TEAM_BOOTSTRAP_RUN=r "$here/bin/delivery-stop-hook.sh" 2>&1 <<<'{}')"; rc1=$?
    o2="$(TEAM_BOOTSTRAP_RUN=r "$here/bin/delivery-stop-hook.sh" 2>&1 <<<'{}')"; rc2=$?
    _chk "$rc1" "2" "AC-2b first block → exit 2"
    _chk "$rc2" "2" "AC-2b repeat identical block → STILL exit 2 (never block→allow)"
    _chk "$(printf '%s' "$o1" | grep -c 'BLOCKED —')" "1" "AC-2b first block is the FULL message"
    # repeat must be terser than the first (de-duped), not a re-emit of the full explanation
    _chk "$([ "$(printf '%s' "$o2" | wc -l)" -lt "$(printf '%s' "$o1" | wc -l)" ] && echo terser || echo same)" \
      "terser" "AC-2b repeat block is de-duped (terse), not a full re-emit"

    # ledger content change → full block re-fires (not treated as the same fingerprint)
    printf '{"id":"B2","kind":"code","status":"announced"}\n' >> .runs/r/batches.jsonl
    o3="$(TEAM_BOOTSTRAP_RUN=r "$here/bin/delivery-stop-hook.sh" 2>&1 <<<'{}')"; rc3=$?
    _chk "$rc3" "2" "AC-2b ledger changed → still exit 2"
    _chk "$(printf '%s' "$o3" | grep -c 'BLOCKED —')" "1" "AC-2b ledger content change → FULL block re-fires"
  )
  rm -rf "$T"
}

echo "WS-2 — Stop-hook de-dup preserves exit 2 (AC-2b):"
ws2_dedup

# ---------------------------------------------------------------------------
# WS-3 — SIGPIPE false-positive: `producer | consumer-that-returns-early` under
# `set -o pipefail` → the consumer short-circuits, the producer gets SIGPIPE(141),
# pipefail makes the pipeline non-zero → a passing check is read as a FAILURE. The
# live instance is check-completeness --final's `printf "$files" | _ac_in_tests` (fires
# only when $files > the 64KB pipe buffer, i.e. big repos). Fix: feed via herestring.
# ---------------------------------------------------------------------------
# GitHub runners start steps with SIGPIPE ignored, and a shell cannot restore a signal ignored at entry, so
# the demonstrated 141 is unreachable there. Run the demonstration with the default disposition.
_sigpipe_default() { python3 -c 'import os,signal,sys; signal.signal(signal.SIGPIPE, signal.SIG_DFL); os.execvp(sys.argv[1], sys.argv[1:])' "$@"; }
ws3_sigpipe() {
  # Demonstrate the class is real (documents WHY the fix matters), then pin the fix.
  _consumer() { while IFS= read -r x; do [ "$x" = "1" ] && return 0; done; return 1; }
  local big; big="$(seq 1 20000)"   # ~115KB > 64KB pipe buffer → forces the SIGPIPE
  local piped herestr
  _sigpipe_default bash -c 'set -o pipefail
    _consumer() { while IFS= read -r x; do [ "$x" = "1" ] && return 0; done; return 1; }
    big="$(seq 1 20000)"; printf "%s\n" "$big" | _consumer'; piped=$?
  ( set -o pipefail; _consumer <<< "$big" ); herestr=$?
  _chk "$piped" "141" "AC-3a the pipe pattern DOES 141 under pipefail (the bug class is real)"
  _chk "$herestr" "0" "AC-3a the herestring pattern is SIGPIPE-free (rc 0, the fix)"

  # Pin the real gate: check-completeness must NOT feed _ac_in_tests through a pipe (the vulnerable form).
  # Exclude comment lines — a comment documenting the anti-pattern must not count as the anti-pattern.
  local pipes; pipes="$(grep -vE '^[[:space:]]*#' "$here/bin/check-completeness.sh" | grep -Ec 'printf[^|]*\|[^|]*_ac_in_tests' || true)"
  _chk "$pipes" "0" "AC-3a check-completeness no longer pipes into _ac_in_tests (herestring instead)"

  # Regression: the gate still works (self-test green).
  local st; ( "$here/bin/check-completeness.sh" --self-test >/dev/null 2>&1 ); st=$?
  _chk "$st" "0" "AC-3a check-completeness --self-test still green after the fix"
}

echo "WS-3 — SIGPIPE false-positive elimination (AC-3a):"
ws3_sigpipe

# ---------------------------------------------------------------------------
# WS-4 — marker reader tolerates ANY valid JSON serialization. Top-level scalar reads
# are already space/newline tolerant; the real residual is NESTED reads (field_in_obj),
# which matched `"obj":{` (compact) and broke on a pretty-printer's `"obj": {` / newline.
# Gates read precond/preflight/enforcement via field_in_obj, so this false-skips them.
# ---------------------------------------------------------------------------
ws4_reader() {
  . "$here/bin/delivery-lib.sh"
  local pretty compact
  pretty="$(python3 -c 'import json;print(json.dumps({"run":"r","intends_code":True,"baseline_sha":"abc123","precond":{"exit":2,"ack":False},"preflight":{"exit":0,"ack":True}},indent=2))')"
  compact="$(python3 -c 'import json;print(json.dumps({"run":"r","intends_code":True,"baseline_sha":"abc123","precond":{"exit":2,"ack":False},"preflight":{"exit":0,"ack":True}},separators=(",",":")))')"

  # AC-4a — top-level scalars read back from the multiline (pretty) marker (already worked; regression pin).
  _chk "$(field_str "$pretty" run)" "r" "AC-4a field_str top-level on pretty marker"
  _chk "$(field_bool "$pretty" intends_code)" "true" "AC-4a field_bool top-level on pretty marker"

  # AC-4a — NESTED reads read back identically to compact (the real fix).
  _chk "$(field_in_obj "$pretty" precond exit)" "2" "AC-4a field_in_obj precond.exit on pretty (multiline)"
  _chk "$(field_in_obj "$pretty" precond ack)" "false" "AC-4a field_in_obj precond.ack on pretty (multiline)"
  _chk "$(field_in_obj "$pretty" preflight exit)" "0" "AC-4a field_in_obj preflight.exit on pretty (multiline)"
  # equivalence: pretty and compact give the SAME nested values
  _chk "$(field_in_obj "$pretty" precond exit)" "$(field_in_obj "$compact" precond exit)" \
    "AC-4a nested read: pretty == compact (round-trip)"

  # AC-4b — the plugin's own writers emit COMPACT single-line (regression pin): record_marker_list output
  # has no interior newline.
  local T; T="$(mktemp -d)"
  ( cd "$T" || exit 1; mkdir -p .runs/r; printf '{"run":"r","intends_code":true}\n' > .runs/r/RUN
    . "$here/bin/delivery-lib.sh"; export TEAM_BOOTSTRAP_RUN=r
    record_marker_list seam_acks '[{"seam":"x","commit":"y"}]'
    _chk "$(wc -l < .runs/r/RUN | tr -d ' ')" "1" "AC-4b marker writer stays single-line (compact)" )
  rm -rf "$T"
}

echo "WS-4 — marker reader multiline/nested robustness (AC-4a/4b):"
ws4_reader

# ---------------------------------------------------------------------------
# WS-5 — a target repo that TRACKS .runs/ makes the delivery gate Sisyphean: git
# restores stale session markers, so `rm` never sticks and every prompt re-blocks (the
# retro's committed-.runs cascade). Preflight must HARD-fail with the untrack remediation.
# ---------------------------------------------------------------------------
_mk_scaffold() { # $1=dir ; sets up a minimal preflight-clean repo (caller adds .runs tracking)
  git init -q; git config user.email a@b.c; git config user.name t
  mkdir -p .runs/r specs docs/adr
  printf '# c\n' > constitution.md
  printf '{"specs_dir":"specs","constitution":"constitution.md","adr_dir":"docs/adr"}\n' > feature.json
  printf '{"run":"r","intends_code":true,"baseline_sha":"HEAD"}\n' > .runs/r/RUN
}
ws5_tracked_runs() {
  local T; T="$(mktemp -d)"
  ( cd "$T" || exit 1; _mk_scaffold
    git add -A; git commit -q -m base                       # .runs/ TRACKED
    local out; out="$(TEAM_BOOTSTRAP_RUN=r "$here/bin/check-preflight.sh" . 2>&1)"
    _chk "$(printf '%s' "$out" | grep -c '\.runs/ is TRACKED')" "1" "AC-5a tracked .runs → HARD with untrack remediation"
    _chk "$(printf '%s' "$out" | grep -c 'git rm -r --cached')" "1" "AC-5a HARD names the exact remediation"
  )
  local T2; T2="$(mktemp -d)"
  ( cd "$T2" || exit 1; _mk_scaffold
    printf '.runs/\n' > .gitignore
    git add -A; git commit -q -m base                       # .runs/ gitignored (untracked)
    local out; out="$(TEAM_BOOTSTRAP_RUN=r "$here/bin/check-preflight.sh" . 2>&1)"
    _chk "$(printf '%s' "$out" | grep -c '\.runs/ is TRACKED')" "0" "AC-5a gitignored .runs → no tracked-.runs HARD (no false positive)"
  )
  rm -rf "$T" "$T2"
}

echo "WS-5 — tracked-.runs preflight hard-fail (AC-5a):"
ws5_tracked_runs

# ---------------------------------------------------------------------------
# WS-6 — plugin version skew: hooks run from $CLAUDE_PLUGIN_ROOT; if that resolves to a
# different plugin VERSION than the bin/ actually invoked, review-types.txt and gate logic
# diverge and dispatches go unrecognized (the retro's 2.19.1-vs-2.28.0 skew). Preflight
# WARNs (detect-and-report) with the reinstall remediation; matched versions → silent.
# ---------------------------------------------------------------------------
ws6_version_skew() {
  local T; T="$(mktemp -d)"
  printf '9.9.9\n' > "$T/VERSION"     # a foreign "live hook" version
  local out
  out="$(CLAUDE_PLUGIN_ROOT="$T" TEAM_BOOTSTRAP_RUN=deliver-run "$here/bin/check-preflight.sh" "$here" 2>&1)"
  _chk "$(printf '%s' "$out" | grep -c 'version skew')" "1" "AC-6 skewed CLAUDE_PLUGIN_ROOT VERSION → WARN"
  _chk "$(printf '%s' "$out" | grep -ci 'reinstall')" "1" "AC-6 skew WARN names the reinstall remediation"
  cp "$here/VERSION" "$T/VERSION"     # matching version
  out="$(CLAUDE_PLUGIN_ROOT="$T" TEAM_BOOTSTRAP_RUN=deliver-run "$here/bin/check-preflight.sh" "$here" 2>&1)"
  _chk "$(printf '%s' "$out" | grep -c 'version skew')" "0" "AC-6 matching version → silent (no false skew)"
  # CLAUDE_PLUGIN_ROOT unset → probe skipped (no spurious warn)
  out="$(env -u CLAUDE_PLUGIN_ROOT TEAM_BOOTSTRAP_RUN=deliver-run "$here/bin/check-preflight.sh" "$here" 2>&1)"
  _chk "$(printf '%s' "$out" | grep -c 'version skew')" "0" "AC-6 no CLAUDE_PLUGIN_ROOT → probe skipped"
  rm -rf "$T"
}

echo "WS-6 — plugin version-skew probe (AC-6):"
ws6_version_skew

# ---------------------------------------------------------------------------
# WS-8 — gate-integrity forced a hand-stamp EVERY batch on pre-existing green-by-skip
# findings outside the batch's delta (the retro's dashboard skips + e2e continue-on-error),
# with no governed-waiver path. Add a governed run-level waiver: violations + a valid
# gate_integrity_waiver → the findings are still SURFACED (not silenced) but the gate is
# waived (exit 0); expired/absent → still blocks. In CI (no marker) → unchanged (blocks).
# ---------------------------------------------------------------------------
ws8_gate_integrity_waiver() {
  local T; T="$(mktemp -d)"
  ( cd "$T" || exit 1; git init -q >/dev/null 2>&1
    mkdir -p .runs/r
    printf '@pytest.mark.skip\n' > gate_test.py   # gate-integrity: sanctioned — fixture line (filename 'gate' + skip token triggers the gate; no def → no orphan FP)
    printf '{"run":"r","intends_code":true}\n' > .runs/r/RUN
    local rc out
    ( TEAM_BOOTSTRAP_RUN=r "$here/bin/check-gate-integrity.sh" . >/dev/null 2>&1 ); rc=$?
    _chk "$rc" "1" "AC-8a green-by-skip, no waiver → exit 1 (blocks)"

    python3 -c 'import json;p=".runs/r/RUN";m=json.load(open(p));m["gate_integrity_waiver"]={"ack":True,"by":"founder","reason":"pre-existing dashboard skips outside this delta","expires":"2099-01-01"};open(p,"w").write(json.dumps(m,separators=(",",":")))'
    out="$(TEAM_BOOTSTRAP_RUN=r "$here/bin/check-gate-integrity.sh" . 2>&1)"; rc=$?
    _chk "$rc" "0" "AC-8b valid governed waiver → exit 0 (waived)"
    _chk "$(printf '%s' "$out" | grep -c 'GREEN-BY-SKIP')" "1" "AC-8b waiver still SURFACES the finding (not silent)"

    python3 -c 'import json;p=".runs/r/RUN";m=json.load(open(p));m["gate_integrity_waiver"]["expires"]="2000-01-01";open(p,"w").write(json.dumps(m,separators=(",",":")))'
    ( TEAM_BOOTSTRAP_RUN=r "$here/bin/check-gate-integrity.sh" . >/dev/null 2>&1 ); rc=$?
    _chk "$rc" "1" "AC-8b expired waiver → exit 1 (re-blocks; not forever)"

    # CI parity: no marker → waiver impossible → still blocks (a real disabled gate is never hidden in CI)
    ( env -u TEAM_BOOTSTRAP_RUN "$here/bin/check-gate-integrity.sh" . >/dev/null 2>&1 ); rc=$?
    _chk "$rc" "1" "AC-8a no marker (CI) → still blocks (waiver is in-session only)"
  )
  rm -rf "$T"
}

echo "WS-8 — gate-integrity governed waiver, findings surfaced (AC-8a/8b):"
ws8_gate_integrity_waiver

# ---------------------------------------------------------------------------
# WS-7 (characterization red-first) DEFERRED — see spec addendum. The common case
# (acceptance/characterization tests as their own batch) is already covered: check-tdd
# skips red for a kind:test batch. The residual (characterization tests that must ALSO
# earn kind:code delivery credit yet have no natural red) is niche and awaits its own batch.
# ---------------------------------------------------------------------------

# ---------------------------------------------------------------------------
# D4 (spec 021) — an mtime TIE is DECLARED, not guessed. Two .runs/*/RUN sharing the newest mtime with
# no .runs/current is not a run to pick between; picking one is `ls -t` falling back to name order, and
# the loser's gates then reason about the wrong run silently.
#
# The resolution must be distinguishable from BOTH "run-x" and "no run at all" — an empty return would
# reach all 29 `m="$(resolve_marker)"` sites as "no active run" and DISARM every marker-gated gate
# (plan §8.2). So a tie yields the sentinel `!ambiguous:mtime-tie`: empty AS A PATH ([ -f ] is false, so
# ordinary gates skip), non-empty AS A SIGNAL (marker_ambiguous is true, so decision gates fail closed).
# The branch is reachable ONLY on the legacy fallback — $TEAM_BOOTSTRAP_RUN and .runs/current both win.
# ---------------------------------------------------------------------------
ws_d4_ambiguity() {
  local T; T="$(mktemp -d)"
  ( cd "$T" || exit 1
    mkdir -p .runs/run-a .runs/run-b
    printf '{"run":"run-a","intends_code":true}\n' > .runs/run-a/RUN
    printf '{"id":"B1","kind":"code","status":"announced"}\n' > .runs/run-a/batches.jsonl
    printf '{"run":"run-b","intends_code":true}\n' > .runs/run-b/RUN
    printf '{"id":"B9","kind":"code","status":"announced"}\n' > .runs/run-b/batches.jsonl
    # IDENTICAL mtime, no .runs/current — the tie the audit reproduced.
    touch -t 202001010000 .runs/run-a/RUN .runs/run-b/RUN
    . "$here/bin/delivery-lib.sh"
    unset TEAM_BOOTSTRAP_RUN

    # AC-9 — no arbitrary pick. resolve_marker must NOT return either run's path.
    local m verdict; m="$(resolve_marker)"
    case "$m" in .runs/run-*/RUN) verdict=picked ;; *) verdict=declined ;; esac
    _chk "$verdict" "declined" \
      "AC-9 an mtime tie with no .runs/current does not silently pick a run"

    # AC-9 — and it is not a bare empty return either: the signal must be distinguishable from "no run".
    _chk "$([ -n "$m" ] && echo signal || echo empty)" "signal" \
      "AC-9 the tie carries a distinguishable sentinel, not a bare empty (29 gates read empty as no-run)"

    # AC-9 — empty AS A PATH: an ordinary marker-gated gate sees [ -f ] false and simply skips.
    _chk "$([ -f "$m" ] && echo isfile || echo notfile)" "notfile" \
      "AC-9 the sentinel is not a real file, so marker-gated gates skip rather than act on a guess"

    # AC-9/AC-10 — the predicate a decision gate reads.
    _chk "$(marker_ambiguous "$m" && echo ambiguous || echo no)" "ambiguous" \
      "AC-10 marker_ambiguous is true for the sentinel"
    _chk "$(marker_ambiguous "" && echo ambiguous || echo no)" "no" \
      "AC-10 marker_ambiguous is false for a bare empty (no run) — the two states are distinct"
    _chk "$(marker_ambiguous ".runs/run-a/RUN" && echo ambiguous || echo no)" "no" \
      "AC-10 marker_ambiguous is false for a real resolved marker"

    # AC-9 — precedence: .runs/current resolves the tie, no sentinel.
    printf 'run-b\n' > .runs/current
    m="$(resolve_marker)"
    _chk "$(basename "$(dirname "$m")" 2>/dev/null)" "run-b" \
      "AC-9 .runs/current takes precedence over the tie — the sentinel is the legacy path only"
    rm -f .runs/current

    # AC-9 — precedence: an explicit $TEAM_BOOTSTRAP_RUN also wins.
    m="$(TEAM_BOOTSTRAP_RUN=run-a resolve_marker)"
    _chk "$(basename "$(dirname "$m")" 2>/dev/null)" "run-a" \
      "AC-9 an explicit \$TEAM_BOOTSTRAP_RUN wins over the tie"
  )
  rm -rf "$T"
}

# AC-10 — the CONSUMER: the Stop hook must treat ambiguity as fail-closed, DISTINCT from "no run"
# (which is a clean exit 0). Same two-run tie, driven through the hook itself.
ws_d4_stop_fail_closed() {
  local T; T="$(mktemp -d)"
  ( cd "$T" || exit 1
    git init -q && git config user.email t@t && git config user.name t
    mkdir -p src && echo base > src/app.js && git add . && git commit -qm base >/dev/null 2>&1
    mkdir -p .runs/run-a .runs/run-b
    for r in run-a run-b; do
      printf '{"run":"%s","pipeline":"full","intends_code":true,"source":"harness"}\n' "$r" > .runs/$r/RUN
      printf '{"id":"B1","kind":"code","status":"announced"}\n' > .runs/$r/batches.jsonl
    done
    touch -t 202001010000 .runs/run-a/RUN .runs/run-b/RUN
    # no .runs/current, no $TEAM_BOOTSTRAP_RUN → the legacy tie is what the hook resolves.
    ( env -u TEAM_BOOTSTRAP_RUN "$here/bin/delivery-stop-hook.sh" </dev/null >/dev/null 2>&1 )
    _chk "$?" "2" "AC-10 the Stop hook fails CLOSED (exit 2) on an ambiguous run, not open"
  )
  rm -rf "$T"
}

echo "D4 — mtime-tie ambiguity is declared (AC-9/AC-10):"
ws_d4_ambiguity
ws_d4_stop_fail_closed

fail="$(cat "$FAILF")"; rm -f "$FAILF"
if [ "$fail" -eq 0 ]; then echo "harness-robustness.test.sh: OK"; exit 0; fi
echo "harness-robustness.test.sh: $fail failure(s)"; exit 1
