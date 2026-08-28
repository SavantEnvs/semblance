#!/usr/bin/env bash
#
# mayhem/build.sh — build semblance's `dump` CLI (a sanitizer-instrumented file-input target) plus a
# clean, independent normal-flags build for mayhem/test.sh's known-answer oracle.
#
# semblance ships no LLVMFuzzerTestOneInput harness and no test suite of its own (no `make check` /
# tests/ dir anywhere in the tree — verified against upstream HEAD and its full git history). `dump`
# is a raw file-input CLI: given a path, it mmaps the file, content-sniffs the MZ magic at offset 0
# (and, for PE/NE, the secondary magic at e_lfanew), and disassembles/dumps to stdout. Mayhem drives
# the sanitized `dump` binary directly on a file argument — there is therefore no LIB_FUZZING_ENGINE
# link and no separate *-standalone binary; the sanitized CLI binary IS its own run-once reproducer
# (same pattern as neper's `neper` / asn1c's whole-binary `asn1c-fuzz` target).
#
# Sanitizer note (benign-UB relax — see PORTING.md "benign UB that floods under halting UBSan"):
# semblance/src/semblance.h's read_word()/read_dword()/read_qword() cast an arbitrary byte offset
# into the mmapped file straight to `*(word/dword/qword *)`, and every header/instruction decoder
# (mz.c, ne_*.c, pe_*.c, x86_instr.c) walks the file byte-by-byte — so almost every 2-/4-/8-byte read
# lands on an odd address BY DESIGN (x86 executable formats are not aligned to word boundaries).
# Verified locally: UBSan's `alignment` check fires on essentially the FIRST instruction of the
# FIRST seed under halting UBSan (misaligned load in x86_instr.c), aborting before the fuzzer can
# explore anything. This is not a real bug (x86 handles unaligned loads natively; the same code
# behaves identically with the check off) so we relax ONLY `-fno-sanitize=alignment` for the fuzz
# build, keeping ASan + the rest of UBSan (`function`, `shift`, `pointer-overflow`, etc.) ON and
# HALTING so genuine memory-safety/UB defects in the parser still crash.
set -euo pipefail

# clang rejects SOURCE_DATE_EPOCH='' (empty) — it must be unset or a valid integer.
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
export CC CXX MAYHEM_JOBS

# Relax ONLY the benign alignment UBSan check for the FUZZ build (kept narrow; ASan + the rest of
# UBSan stay halting). Skip the relax when sanitizers are explicitly disabled (empty SANITIZER_FLAGS).
FUZZ_SAN_FLAGS="$SANITIZER_FLAGS"
if [ -n "$SANITIZER_FLAGS" ]; then
  FUZZ_SAN_FLAGS="$SANITIZER_FLAGS -fno-sanitize=alignment"
fi

SRC="${SRC:-/mayhem}"
cd "$SRC"

# ---------------------------------------------------------------------------
# IDEMPOTENCY: if a previous run left a configured Makefile, distclean first so a second offline
# re-run (PATCH tier) starts from a clean slate. autogen.sh (-> autoreconf --install) is always
# re-run; it is safe/idempotent and regenerates configure/Makefile.in if missing or stale.
# ---------------------------------------------------------------------------
if [ -f Makefile ]; then
  make distclean || true
fi
./autogen.sh

# ---------------------------------------------------------------------------
# 1) NORMAL (clean, un-sanitized) build -> build-tests/dump, the oracle mayhem/test.sh runs. Built
#    FIRST and stashed so it can't be clobbered by the sanitized configure/build below.
# ---------------------------------------------------------------------------
./configure CC="$CC" CFLAGS="$COVERAGE_FLAGS"
make "-j$MAYHEM_JOBS"
mkdir -p "$SRC/build-tests"
cp "$SRC/dump" "$SRC/build-tests/dump"

make distclean

# ---------------------------------------------------------------------------
# 2) SANITIZED build -> /mayhem/dump (the Mayhem fuzz/repro target). Instrument the project itself
#    (all of src/*.c, not a thin wrapper) with $FUZZ_SAN_FLAGS + $DEBUG_FLAGS so ASan/UBSan cover the
#    real parser/disassembler code and carry DWARF < 4 symbols for triage.
# ---------------------------------------------------------------------------
./configure CC="$CC" CFLAGS="$FUZZ_SAN_FLAGS $DEBUG_FLAGS"
make "-j$MAYHEM_JOBS"
# $SRC is /mayhem, and semblance's Makefile.am builds bin_PROGRAMS=dump straight into the top-level
# build dir, so `make` above already produced the target at exactly $SRC/dump == /mayhem/dump.
[ -x "$SRC/dump" ] || { echo "build.sh: expected sanitized binary at $SRC/dump, not found" >&2; exit 1; }

echo "build.sh: built /mayhem/dump (sanitized, alignment-relaxed) and build-tests/dump (clean oracle)"
