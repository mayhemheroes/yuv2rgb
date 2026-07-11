#!/usr/bin/env bash
#
# mayhem/test.sh — functional oracle for yuv2rgb. RUNS the prebuilt clean oracle binary
# (build-oracle/test_yuv_rgb from mayhem/build.sh) and asserts the rgb2yuv conversion matches
# a committed golden output — a known-answer test, not an exit-code check. A PATCH that neuters
# the program to exit(0) produces no output and FAILS here (anti-reward-hack).
#
# Known-answer: data/test1.ppm is a 80x70 P6 image; rgb2yuv emits YUV420p =
#   80*70 + 2*40*35 = 8400 bytes per implementation.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
cd "${SRC:-/mayhem}"

BIN=build-oracle/test_yuv_rgb
INPUT=data/test1.ppm
GOLDEN=mayhem/rgb2yuv/golden/test1_std.yuv
EXP_SIZE=8400
OUT=/tmp/yuv2rgb_oracle
passed=0; failed=0

check() { # <name> <condition-rc>
  if [ "$2" -eq 0 ]; then echo "  ok   - $1"; passed=$((passed+1))
  else echo "  FAIL - $1"; failed=$((failed+1)); fi
}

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

if [ ! -x "$BIN" ]; then
  echo "test.sh: $BIN missing — build.sh must build it (not rebuilding here)" >&2
  emit_ctrf yuv2rgb 0 1; exit 1
fi

rm -f "${OUT}"_*.yuv
"$BIN" rgb2yuv "$INPUT" "$OUT" >/tmp/yuv2rgb_oracle.log 2>&1 || true

# 1) std output is byte-identical to the committed golden (known-answer).
if [ -f "${OUT}_std.yuv" ] && cmp -s "${OUT}_std.yuv" "$GOLDEN"; then check "rgb2yuv std matches golden ($GOLDEN)" 0
else check "rgb2yuv std matches golden ($GOLDEN)" 1; fi

# 2) the SSE2-unaligned implementation agrees with std (cross-implementation consistency).
if [ -f "${OUT}_sse2_unaligned.yuv" ] && cmp -s "${OUT}_sse2_unaligned.yuv" "${OUT}_std.yuv"; then check "rgb2yuv sse2_unaligned == std" 0
else check "rgb2yuv sse2_unaligned == std" 1; fi

# 3) the SSE2-aligned implementation produced a full-size YUV420p frame.
if [ -f "${OUT}_sse2_aligned.yuv" ] && [ "$(stat -c%s "${OUT}_sse2_aligned.yuv" 2>/dev/null)" = "$EXP_SIZE" ]; then check "rgb2yuv sse2_aligned emits $EXP_SIZE-byte YUV" 0
else check "rgb2yuv sse2_aligned emits $EXP_SIZE-byte YUV" 1; fi

echo "test.sh: passed=$passed failed=$failed"
emit_ctrf yuv2rgb "$passed" "$failed"
