#!/usr/bin/env bash
#
# mayhem/build.sh — build the yuv2rgb fuzz target and the functional oracle.
#
# The project is a tiny C library (yuv_rgb.c) plus a driver (test_yuv_rgb.c) that converts
# between YUV420p and RGB. The driver is file-input based: `test_yuv_rgb rgb2yuv <input.ppm>
# <out>` reads a binary PPM and writes the converted YUV. That driver IS the Mayhem target
# (the archived original fuzzed `test_yuv_rgb rgb2yuv @@`), so we build it two ways:
#   build/test_yuv_rgb         sanitized + DWARF  -> the Mayhem target (finds the OOB defects)
#   build-oracle/test_yuv_rgb  normal flags       -> the mayhem/test.sh functional oracle
# Everything comes from the two upstream source files; no network, no upstream edits.
set -euo pipefail

# clang rejects SOURCE_DATE_EPOCH='' (empty) — it must be unset or a valid integer.
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH

# Build knobs from the environment (base image exports the defaults); fall back for a bare run.
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
export SANITIZER_FLAGS DEBUG_FLAGS CC MAYHEM_JOBS COVERAGE_FLAGS

cd "${SRC:-/mayhem}"

SRCS="test_yuv_rgb.c yuv_rgb.c"
# -std=c99 matches upstream's CMakeLists; -march-independent (SSE2 is x86-64 baseline, which is
# all yuv_rgb's intrinsics need). We do NOT pass upstream's -Werror -pedantic: those exist to keep
# upstream's own CI honest, and clang-19 flags benign warnings in this 2016-era C as errors.

# 1) Sanitized fuzz target — the PROJECT ITSELF is instrumented (not just a harness), so ASan/UBSan
#    see bugs inside yuv_rgb.c. -O1 keeps frames readable for triage; $DEBUG_FLAGS after the
#    sanitizer flags so -gdwarf-3 wins (DWARF must be < 4 for Mayhem triage).
mkdir -p build
# shellcheck disable=SC2086
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -O1 -std=c99 -I. $SRCS -o build/test_yuv_rgb -lm

# 2) Clean oracle build (NO sanitizers) so mayhem/test.sh is an honest functional oracle that won't
#    false-fail on benign UB. $COVERAGE_FLAGS is empty by default (a coverage build appends it here).
mkdir -p build-oracle
# shellcheck disable=SC2086
$CC -O2 $COVERAGE_FLAGS -std=c99 -I. $SRCS -o build-oracle/test_yuv_rgb -lm

echo "build.sh: built build/test_yuv_rgb (sanitized) and build-oracle/test_yuv_rgb (oracle)"
