#!/usr/bin/env bash
#
# mayhem/test.sh — RUN this repo's OWN functional test suite (already built by mayhem/build.sh).
# exit 0 = pass. EDIT per repo. PATCH-grade oracle: after an agent patches the source, the grader
# rebuilds (build.sh) then runs this. DELETE this file if the repo has no meaningful tests.
#
# IMPORTANT:
#  * Must assert BEHAVIOR/OUTPUT, not just exit status. The oracle has to check asserted values /
#    golden-output diffs / known-answer results — so a PATCH that "fixes" a bug by making the program
#    exit(0) (or any no-op) FAILS here. Running inputs and checking only "exit 0 / didn't crash" is
#    NOT a functional test (it's trivially reward-hackable) — use the project's real assertion suite.
#  * Do NOT build here — mayhem/build.sh already compiled the test suite (with the project's normal
#    flags). This script only RUNS the pre-built tests and reports counts. If the test runner is
#    missing, that's a build.sh bug — fail loudly rather than silently rebuilding.
#  * REQUIRED OUTPUT — a CTRF (https://ctrf.io) summary so Mayhem/the PATCH grader reads the counts:
#      - writes a CTRF JSON report to ${CTRF_REPORT:-$SRC/ctrf-report.json}, and
#      - prints a one-line `CTRF {...}` marker to stdout (same JSON, compact).
#    Only `results.summary` (with tests/passed/failed/pending/skipped/other) is required.
#    Use the emit_ctrf helper below; it computes tests = passed+failed+skipped and sets the exit
#    code (0 iff failed==0). Map your framework's output to passed/failed/skipped.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"   # build parallelism; env-overridable, falls back to nproc (use -j"$MAYHEM_JOBS")
cd "$SRC"

# emit_ctrf <tool> <passed> <failed> [skipped] [pending] [other]
# Writes a CTRF report (file + stdout `CTRF {...}` marker) and returns non-zero iff failed>0.
emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

# Two upstream suites, both built by mayhem/build.sh with normal flags:
#  1. clink's own clatch unit tests for the code the str-iter and ecma48 targets fuzz
#     (clink/core/test: str_iter, str_convert, str_tokeniser, str, wstr, str_compare,
#     linear_allocator; clink/terminal/test/ecma48.cpp), linked into mayhem/out/tests/clink-unit-tests.
#     Each REQUIREs known decoded code points, token boundaries, formatted strings and escape-code
#     fields. The rest of clink/*/test needs Lua, readline or the Win32 filesystem layer.
#  2. git's t3070-wildmatch.sh known-answer suite (sharness), shipped with clink's bundled
#     wildmatch, run unchanged against the test-wildmatch helper. Each case asserts match / no-match
#     for a pattern and string, so a neutered helper fails the "no match" and "match" cases alike.
UNIT="$SRC/mayhem/out/tests/clink-unit-tests"
HELPER="$SRC/mayhem/out/tests/test-wildmatch"
for b in "$UNIT" "$HELPER"; do
  [ -x "$b" ] || { echo "test.sh: $b missing — mayhem/build.sh did not build it" >&2; emit_ctrf clatch+sharness 0 1 0; exit 1; }
done

work="$(mktemp -d "${TMPDIR:-/tmp}/clink-tests.XXXXXX")"
trap 'rm -rf "$work"' EXIT

# --- 1. clatch unit tests. clatch prints "ok <name>" per passing test and ends with
# " tests:N  failed:M  asserts:K". "ecma48 osc envvar" expands %COMPUTERNAME%, which Windows
# always sets; give it a value.
ulog="$work/clatch.log"
( cd "$work" && COMPUTERNAME=clink-test "$UNIT" ) >"$ulog" 2>&1
urc=$?
tr '\r' '\n' <"$ulog" | grep -v '^ok ' | grep -v '^\.\.\.' | grep -v '^$' | head -40
summary=$(grep -Eo 'tests:[0-9]+ +failed:[0-9]+' "$ulog" | tail -1)
u_tests=$(echo "$summary" | sed -nE 's/tests:([0-9]+).*/\1/p'); u_tests=${u_tests:-0}
u_failed=$(echo "$summary" | sed -nE 's/.*failed:([0-9]+)/\1/p'); u_failed=${u_failed:-0}
u_passed=$(( u_tests - u_failed ))
# The runner must have run its tests and agree with its own exit status; a crash, an empty run or
# a missing summary is a failure.
if [ "$u_tests" -eq 0 ] || { [ "$urc" -ne 0 ] && [ "$u_failed" -eq 0 ]; } || { [ "$urc" -eq 0 ] && [ "$u_failed" -ne 0 ]; }; then
  u_failed=$(( u_failed + 1 ))
fi
echo "clatch: $u_passed passed, $u_failed failed (exit $urc)"

# --- 2. wildmatch t3070
cp "$SRC/wildmatch/tests/sharness.sh" "$SRC/wildmatch/tests/t3070-wildmatch.sh" "$work/"
mkdir -p "$work/bin"
ln -s "$HELPER" "$work/bin/test-wildmatch"
log="$work/t3070.log"
( cd "$work" && PATH="$work/bin:$PATH" SHARNESS_TEST_DIRECTORY="$work" sh ./t3070-wildmatch.sh ) >"$log" 2>&1
rc=$?
passed=$(grep -c '^ok ' "$log" || true)
failed=$(grep -c '^not ok ' "$log" || true)
grep '^not ok ' "$log" | head -20
tail -3 "$log"
# The suite must have actually run its cases; a crash or empty run is a failure.
if [ "$passed" -eq 0 ] || { [ "$rc" -ne 0 ] && [ "$failed" -eq 0 ]; }; then
  failed=$(( failed + 1 ))
fi
emit_ctrf clatch+sharness "$(( passed + u_passed ))" "$(( failed + u_failed ))" 0
