#!/usr/bin/env bash
# Build the libraries for the xcore in the pinned builder image.
#
#   tools/ci/build_xcore.sh
#
# Environment:
#   CONTAINER_RUNTIME   docker or podman. Default: docker if installed, else podman.
#   JOBS                parallel make jobs. Default: all processors.
#
# Each run is a clean build in build_xcore/. CMake cannot configure an existing
# build folder again: it applies the patch of lib_tflite_micro a second time,
# and that fails.
#
# The build does not run the code. That needs XMOS hardware.
set -euo pipefail

# Tag v3.0.0, XTC 15.2.1. The image needs no XMOS account.
BUILDER_IMAGE="ghcr.io/xmos/xcore_builder@sha256:2e3c38d2c493e8d21d6f3a85e7c565d197d766d1b3a631655ec015f835df05c1"
TOOLS_PATH="/XMOS/XTC/15.2.1"

SOURCE_PATH="/build/fwk_voice"

# The example links all libraries, so the build also finds a symbol that is
# not defined. The other examples add minutes and find no more.
TARGETS=(
    fwk_voice_module_lib_adec
    fwk_voice_module_lib_aec
    fwk_voice_module_lib_agc
    fwk_voice_module_lib_ic
    fwk_voice_module_lib_ns
    fwk_voice_module_lib_vnr_features
    fwk_voice_module_lib_vnr_inference
    fwk_voice_example_bare_metal_pipeline_multi_thread
)

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
JOBS="${JOBS:-$(nproc)}"

if [ -z "${CONTAINER_RUNTIME:-}" ]; then
    if command -v docker > /dev/null; then
        CONTAINER_RUNTIME=docker
    else
        CONTAINER_RUNTIME=podman
    fi
fi

# lib_xcore_math, which CMake fetches, has a submodule with an SSH address.
# The container has no GitHub SSH key, so git must fetch it with HTTPS.
"$CONTAINER_RUNTIME" run --rm \
    -v "$ROOT:$SOURCE_PATH" -w "$SOURCE_PATH" \
    -e GIT_CONFIG_COUNT=1 \
    -e GIT_CONFIG_KEY_0="url.https://github.com/.insteadOf" \
    -e GIT_CONFIG_VALUE_0="git@github.com:" \
    "$BUILDER_IMAGE" bash -c "
        set -euo pipefail
        cd $TOOLS_PATH
        set +u; source SetEnv; set -u
        cd $SOURCE_PATH
        rm -rf build_xcore
        cmake -B build_xcore --toolchain xmos_cmake_toolchain/xs3a.cmake
        make -C build_xcore -j$JOBS ${TARGETS[*]}
    "
