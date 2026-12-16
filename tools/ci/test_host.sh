#!/usr/bin/env bash
# Build the AGC unit tests for the host (x86) and run them.
#
#   tools/ci/test_host.sh
#
# Needs: git, cmake 3.21 or later, make, gcc, g++, python3 and ruby.
#
# Environment:
#   JOBS   parallel make jobs. Default: all processors.
#
# Each run is a clean build in build_host/. CMake cannot configure an existing
# build folder again: it applies the patch of lib_tflite_micro a second time,
# and that fails.
#
# The host build uses the C reference code of lib_xcore_math, not the assembly
# code for the xcore. A pass here does not prove the same result on the chip.
#
# These are the only tests of this repository that run without XMOS hardware,
# the XMOS Python models or the XMOS audio files. See .github/workflows/ci.yml.
set -euo pipefail

# The master branch of the XMOS fork of Unity, version 2.4.3 with XMOS changes.
UNITY_REPOSITORY="https://github.com/xmos/Unity.git"
UNITY_COMMIT="0e50926b52d8f27bfaa3b7c43e04c98f4f98ad21"

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
JOBS="${JOBS:-$(nproc)}"
BUILD="$ROOT/build_host"

# lib_xcore_math, which CMake fetches, has a submodule with an SSH address.
# A machine without a GitHub SSH key must fetch it with HTTPS.
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0="url.https://github.com/.insteadOf"
export GIT_CONFIG_VALUE_0="git@github.com:"

rm -rf "$BUILD"
git init --quiet "$BUILD/deps/Unity"
git -C "$BUILD/deps/Unity" fetch --quiet --depth 1 "$UNITY_REPOSITORY" "$UNITY_COMMIT"
git -C "$BUILD/deps/Unity" checkout --quiet FETCH_HEAD

cmake -S "$ROOT" -B "$BUILD" -DFWK_VOICE_BUILD_TESTS=ON -DTEST_ONLY_DEPS_ROOT="$BUILD/deps"
make -C "$BUILD/test/lib_agc" -j"$JOBS"

# Run all tests, also after a failure, to show each failed test in one run.
failed=0
for test in "$BUILD"/test/lib_agc/test_process_frame/bin/fwk_voice_agc_test_*; do
    echo "== $(basename "$test")"
    "$test" || failed=1
done
exit "$failed"
