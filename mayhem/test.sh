#!/usr/bin/env bash
#
# mayhem/test.sh — functional oracle for semblance's `dump` disassembler. Upstream ships NO test
# suite (no `make check`, no tests/ directory, no sample MZ/NE/PE binaries anywhere in the tree or
# its git history), so this is an AUTHORED known-answer oracle: it runs the clean (un-sanitized)
# oracle binary mayhem/build.sh built at build-tests/dump against the hand-crafted minimal DOS (MZ)
# executable mayhem/dump/testsuite/golden.mz (a 3-instruction real-mode program: `mov ax, 1234h` /
# `int 21h` / `ret`) and does a byte-exact diff of dump's FULL stdout against a golden reference —
# asserting the module type, the parsed header fields (entry point), AND the disassembled mnemonic
# sequence. A PATCH that breaks header parsing, breaks the x86 decoder, or no-ops the program (e.g.
# `exit(0)` with no output) changes or empties stdout and FAILS this diff (anti-reward-hack).
#
# RUNS the prebuilt oracle binary (no compiling here — mayhem/build.sh already built it with normal,
# un-sanitized flags so this stays an honest functional oracle, independent of the sanitized fuzz
# binary at /mayhem/dump).
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
cd "${SRC:-/mayhem}"

ORACLE_BIN=build-tests/dump
GOLDEN_INPUT=mayhem/dump/testsuite/golden.mz
passed=0; failed=0

# emit_ctrf <tool> <passed> <failed> [skipped]
emit_ctrf() {
  local tool="$1" p="$2" f="$3" s="${4:-0}"
  local tests=$(( p + f + s ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": { "tests": $tests, "passed": $p, "failed": $f, "pending": 0, "skipped": $s, "other": 0 }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":0,"skipped":%d,"other":0}}}\n' \
    "$tool" "$tests" "$p" "$f" "$s"
  [ "$f" -eq 0 ]
}

if [ ! -x "$ORACLE_BIN" ]; then
  echo "test.sh: oracle binary $ORACLE_BIN missing — build.sh must build it (not rebuilding here)" >&2
  emit_ctrf semblance-dump-oracle 0 1
  exit $?
fi
if [ ! -f "$GOLDEN_INPUT" ]; then
  echo "test.sh: golden fixture $GOLDEN_INPUT missing" >&2
  emit_ctrf semblance-dump-oracle 0 1
  exit $?
fi

# The golden reference is dump's FULL, byte-exact stdout for golden.mz, captured from a known-good
# build. Every line here is a real assertion: module type, header fields (entry point 0), and the
# disassembled instruction stream (mov/int/ret with their exact operands).
GOLDEN_OUTPUT=$(cat <<'EOF'
File: mayhem/dump/testsuite/golden.mz
Module type: MZ (DOS executable)

Minimum extra allocation: 0 bytes
Maximum extra allocation: 1048560 bytes
Initial stack location: 0x100
Program entry point: 0
Overlay number: 0

Code (start = 0x20, length = 0x10):

00000 <no name>:
00000:	b8 34 12                  mov	ax, 1234h
00003:	cd 21                     int	21h
00005:	c3                        ret
     ...
EOF
)

got=$("$ORACLE_BIN" "$GOLDEN_INPUT" 2>&1)
if [ "$got" = "$GOLDEN_OUTPUT" ]; then
  echo "  ok   - dump($GOLDEN_INPUT) matches golden disassembly (entry point 0; mov/int/ret decoded)"
  passed=$((passed+1))
else
  echo "  FAIL - dump($GOLDEN_INPUT) does not match golden disassembly"
  diff <(printf '%s\n' "$GOLDEN_OUTPUT") <(printf '%s\n' "$got") || true
  failed=$((failed+1))
fi

echo "test.sh: passed=$passed failed=$failed"
emit_ctrf semblance-dump-oracle "$passed" "$failed"
