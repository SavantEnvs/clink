#!/usr/bin/env bash
#
# mayhem/build.sh — build clink's fuzz harnesses and the wildmatch test helper.
#
# clink itself is a Windows-only program (premake5 + Visual Studio; core/base.h #errors without
# _WIN32), so there is no upstream Linux build to drive. Instead this compiles the portable
# parsing cores from the upstream tree directly, with the sanitizer flags, behind a tiny Win32
# stand-in header (mayhem/stub/Windows.h):
#   clink/core      str_iter / str_convert / str / str_tokeniser / str_compare (UTF-8, tokenising)
#   clink/terminal  ecma48_iter + wcwidth (escape-sequence parser)
#   lua/src         the bundled Lua 5.2 interpreter (minus the host/io/os/package files)
#   wildmatch       the bundled glob matcher
# It also builds two upstream test suites with normal flags for mayhem/test.sh: clink's clatch unit
# tests for core/str* and ecma48 (Linux runner in mayhem/tests/) and wildmatch's test helper.
# Objects go to mayhem/out/ (gitignored); everything is rebuilt each run, so re-runs are idempotent.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
: "${SRC:=/mayhem}"
export SANITIZER_FLAGS DEBUG_FLAGS CC CXX LIB_FUZZING_ENGINE MAYHEM_JOBS COVERAGE_FLAGS

cd "$SRC"
OUT="$SRC/mayhem/out"
OBJ="$OUT/obj"
rm -rf "$OUT"
mkdir -p "$OBJ"/{core,terminal,lua,wildmatch,mayhem}

# -fsanitize=fuzzer-no-link gives the project code SanitizerCoverage edges when the fuzzer engine
# is libFuzzer; it is only added when LIB_FUZZING_ENGINE asks for libFuzzer.
COV=""
case "$LIB_FUZZING_ENGINE" in *fuzzer*) COV="-fsanitize=fuzzer-no-link" ;; esac

CFLAGS_FUZZ="$SANITIZER_FLAGS $COV $DEBUG_FLAGS -O1"
WIN_DEFS="-D_WIN32 -DUNICODE -D_UNICODE"
CXX_INC="-I$SRC/mayhem/stub -I$SRC/clink/core/include -I$SRC/clink/core/include/core -I$SRC/clink/terminal/include -I$SRC/clink/terminal/include/terminal -I$SRC/clink/terminal/src"
# UBSan's pointer-overflow check is relaxed for clink's C++ code only (ASan and the rest of UBSan
# stay on and halting): str_iter's `len = -1` means "up to the NUL", stored as `m_ptr + size_t(-1)`
# (str_iter.h), and str_convert.cpp's measuring pass computes `nullptr + max_length - 1`. Both are
# by-design sentinels hit on every input, so the check would stop the fuzzer on its first exec.
CXXFLAGS_FUZZ="$CFLAGS_FUZZ -fno-sanitize=pointer-overflow -std=c++17 -w -fno-exceptions -include $SRC/mayhem/stub/Windows.h $WIN_DEFS $CXX_INC"

pids=()
compile() {  # compile <out.o> <compiler + args...>
  local o="$1"; shift
  "$@" -c -o "$o" &
  pids+=($!)
  if [ "${#pids[@]}" -ge "$MAYHEM_JOBS" ]; then wait "${pids[0]}"; pids=("${pids[@]:1}"); fi
}
wait_all() { local p; for p in "${pids[@]}"; do wait "$p"; done; pids=(); }

# clink/core
CORE_SRCS="str_iter str_convert str str_tokeniser str_compare linear_allocator"
for f in $CORE_SRCS; do
  compile "$OBJ/core/$f.o" $CXX $CXXFLAGS_FUZZ "$SRC/clink/core/src/$f.cpp"
done
# clink/terminal
for f in ecma48_iter; do
  compile "$OBJ/terminal/$f.o" $CXX $CXXFLAGS_FUZZ "$SRC/clink/terminal/src/$f.cpp"
done
# lua (exclude the standalone interpreter/compiler and host-OS libraries: io, os, package, linit)
LUA_OBJS=()
for c in "$SRC"/lua/src/*.c; do
  b="$(basename "$c" .c)"
  case "$b" in lua|luac|liolib|loadlib|loslib|linit) continue ;; esac
  # ltable.c hashes numbers by summing their int words (hashnum) and indexes with `key - 1`,
  # both relying on wrapping signed arithmetic; any float table key trips UBSan's
  # signed-integer-overflow there, so that one check is relaxed on that one file.
  # Across lua/src, float-cast-overflow is relaxed too: Lua 5.2 converts numbers to C integers with
  # a plain cast (lua_number2integer, luaconf.h) and documents out-of-range results as
  # "truncated in some non-specified way" (lua_tointeger), so `string.rep("x", 1e300)` hits it.
  extra="-fno-sanitize=float-cast-overflow"
  [ "$b" = ltable ] && extra="$extra -fno-sanitize=signed-integer-overflow"
  compile "$OBJ/lua/$b.o" $CC $CFLAGS_FUZZ $extra -w -DLUA_HEAP_REALLOC=realloc "-Dstrnicmp=strncasecmp" -include strings.h -I"$SRC/mayhem/stub" -I"$SRC/lua/src" "$c"
  LUA_OBJS+=("$OBJ/lua/$b.o")
done
# wildmatch
compile "$OBJ/wildmatch/wildmatch.o" $CC $CFLAGS_FUZZ -w -I"$SRC/wildmatch" "$SRC/wildmatch/wildmatch/wildmatch.c"
# harnesses + glue
compile "$OBJ/mayhem/lsan_off.o" $CXX $SANITIZER_FLAGS $DEBUG_FLAGS "$SRC/mayhem/lsan_off.cc"
compile "$OBJ/mayhem/standalone_main.o" $CC $SANITIZER_FLAGS $DEBUG_FLAGS "$STANDALONE_FUZZ_MAIN"
compile "$OBJ/mayhem/fuzz_str_iter.o" $CXX $CXXFLAGS_FUZZ "$SRC/mayhem/harnesses/fuzz_str_iter.cpp"
compile "$OBJ/mayhem/fuzz_ecma48.o" $CXX $CXXFLAGS_FUZZ "$SRC/mayhem/harnesses/fuzz_ecma48.cpp"
compile "$OBJ/mayhem/term_shim.o" $CXX $CXXFLAGS_FUZZ "$SRC/mayhem/harnesses/term_shim.cpp"
compile "$OBJ/mayhem/fuzz_lua.o" $CC $CFLAGS_FUZZ -I"$SRC/lua/src" "$SRC/mayhem/harnesses/fuzz_lua.c"
compile "$OBJ/mayhem/lua_shim.o" $CC $CFLAGS_FUZZ -I"$SRC/lua/src" "$SRC/mayhem/harnesses/lua_shim.c"
compile "$OBJ/mayhem/fuzz_wildmatch.o" $CC $CFLAGS_FUZZ -I"$SRC/wildmatch" "$SRC/mayhem/harnesses/fuzz_wildmatch.c"
wait_all

CORE_OBJS=(); for f in $CORE_SRCS; do CORE_OBJS+=("$OBJ/core/$f.o"); done
TERM_OBJS=("$OBJ/terminal/ecma48_iter.o" "$OBJ/mayhem/term_shim.o")

link() {  # link <name> <driver: cc|cxx> <objs...>
  local name="$1" drv="$2"; shift 2
  local L; [ "$drv" = cxx ] && L="$CXX" || L="$CC"
  $L $SANITIZER_FLAGS $DEBUG_FLAGS $LIB_FUZZING_ENGINE "$@" "$OBJ/mayhem/lsan_off.o" -lstdc++ -lm -o "$OUT/$name"
  $L $SANITIZER_FLAGS $DEBUG_FLAGS "$OBJ/mayhem/standalone_main.o" "$@" "$OBJ/mayhem/lsan_off.o" -lstdc++ -lm -o "$OUT/$name-standalone"
}
link fuzz_str_iter  cxx "$OBJ/mayhem/fuzz_str_iter.o" "${CORE_OBJS[@]}"
link fuzz_ecma48    cxx "$OBJ/mayhem/fuzz_ecma48.o" "${TERM_OBJS[@]}" "${CORE_OBJS[@]}"
link fuzz_lua       cc  "$OBJ/mayhem/fuzz_lua.o" "$OBJ/mayhem/lua_shim.o" "${LUA_OBJS[@]}"
link fuzz_wildmatch cc  "$OBJ/mayhem/fuzz_wildmatch.o" "$OBJ/wildmatch/wildmatch.o"

# Test suite: upstream's git-derived wildmatch helper (wildmatch/tests/test-wildmatch.c), built
# with normal flags; mayhem/test.sh runs upstream's t3070-wildmatch.sh against it.
mkdir -p "$OUT/tests"
$CC -O2 $COVERAGE_FLAGS -I"$SRC/wildmatch" "$SRC/wildmatch/tests/test-wildmatch.c" \
    "$SRC/wildmatch/wildmatch/wildmatch.c" -o "$OUT/tests/test-wildmatch"

# Test suite 2: upstream's own clatch unit tests for the clink code the str-iter and ecma48 targets
# fuzz (clink_test in premake5.lua builds them from these same files). Built with normal flags
# (no sanitizers, asserts on) into a separate object dir, against mayhem/tests/pch.h + main.cpp, the
# Linux stand-ins for clink/test/src's Windows console runner. The other clink/*/test files need
# Lua, readline, settings or the filesystem layer (os.cpp, path.cpp), none of which build here.
TOBJ="$OUT/tests/obj"
mkdir -p "$TOBJ"
CXXFLAGS_TEST="-O1 -g $COVERAGE_FLAGS -std=c++17 -w -DCLINK_STUB_UNIT_TESTS -include $SRC/mayhem/stub/Windows.h $WIN_DEFS -I$SRC/mayhem/tests -I$SRC/clink/test/src $CXX_INC"
UNIT_TESTS="clink/core/test/str_iter clink/core/test/str_convert clink/core/test/str_tokeniser clink/core/test/str clink/core/test/str_compare clink/core/test/wstr clink/core/test/linear_allocator clink/terminal/test/ecma48"
TEST_OBJS=()
for f in $CORE_SRCS; do
  compile "$TOBJ/core_$f.o" $CXX $CXXFLAGS_TEST "$SRC/clink/core/src/$f.cpp"; TEST_OBJS+=("$TOBJ/core_$f.o")
done
compile "$TOBJ/ecma48_iter.o" $CXX $CXXFLAGS_TEST "$SRC/clink/terminal/src/ecma48_iter.cpp"
compile "$TOBJ/term_shim.o" $CXX $CXXFLAGS_TEST "$SRC/mayhem/harnesses/term_shim.cpp"
compile "$TOBJ/main.o" $CXX $CXXFLAGS_TEST "$SRC/mayhem/tests/main.cpp"
TEST_OBJS+=("$TOBJ/ecma48_iter.o" "$TOBJ/term_shim.o" "$TOBJ/main.o")
for t in $UNIT_TESTS; do
  o="$TOBJ/test_$(basename "$(dirname "$(dirname "$t")")")_$(basename "$t").o"
  compile "$o" $CXX $CXXFLAGS_TEST "$SRC/$t.cpp"; TEST_OBJS+=("$o")
done
wait_all
$CXX $COVERAGE_FLAGS "${TEST_OBJS[@]}" -o "$OUT/tests/clink-unit-tests"

ls -l "$OUT"
