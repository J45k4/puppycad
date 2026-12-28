#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
case ${1:-build} in
    build|test|web|sdk|verify) ;;
    release) export PUPPYCAD_NATIVE_PIPELINE=linux-cxx ;;
    *) echo "Usage: ./build.sh [build|release|test [path...] [flextest options]|web|sdk|verify [file.flex ...]]" >&2; exit 2 ;;
esac
output="$PWD/workdir/flexscript"
mkdir -p "$output"
stage=$(mktemp -d "$output/.build-XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT

source tools/sdk.sh
pcad_sdk "$output" "$stage" "${1:-build}"
sdk_root=${FLEXSCRIPT_LIB%/libs}
# The launcher inherits FLEX_COMPILER when invoked from a test. Only a
# compiler outside the selected SDK needs the direct pipeline by default.
pipeline=${PUPPYCAD_NATIVE_PIPELINE:-ir}
if [[ ! "$FLEX_COMPILER" -ef "$sdk_root/flexscript" ]]; then
    pipeline=${PUPPYCAD_NATIVE_PIPELINE:-direct}
fi
if [[ ${1:-build} == sdk ]]; then
    [[ "$FLEX_COMPILER" -ef "$sdk_root/flexscript" ]] || {
        echo "For a standalone SDK, unset FLEX_COMPILER or use the selected SDK's flexscript." >&2
        exit 1
    }
    printf '%s\n' "$sdk_root"
    exit
fi
if [[ ${1:-build} == test || ( -f "$sdk_root/tools/flextest.flex" && ! -x "$output/flextest" ) ]]; then
    # Compile with the selected SDK even when both compiler and library are overridden.
    "$FLEX_COMPILER" --native-pipeline direct "$sdk_root/tools/flextest.flex" -o "$stage/flextest"
    mv "$stage/flextest" "$output/flextest"
fi
if [[ ${1:-build} == test && " $* " == *" --list "* ]]; then
    shift
    "$output/flextest" "$@"
    exit
fi

pcad_stage_app_sdk "$sdk_root" "$stage/app"
if [[ ${1:-build} == verify ]]; then
    shift
    if (( $# == 0 )); then set -- server/verified.flex --no-trusted; fi
    "$FLEX_COMPILER" verify "$@"
elif [[ ${1:-build} == web ]]; then
    # Build the native server before replacing modules with browser variants.
    "$FLEX_COMPILER" --native-pipeline direct server/web-server.flex -o "$stage/puppycad-server"
    cp -aL "$sdk_root/platform/wasm/." "$stage/app/"
    if grep -Fq 'native_callback(hsa_agent_cb)' "$stage/app/lib/hsa.flex"; then
        patch --silent --forward --fuzz=0 -d "$stage/app/lib" -p1 < patches/wasm-no-hsa-callbacks.patch
    fi
    "$FLEX_COMPILER" --target wasm32 main.flex -o "$stage/puppycad.wasm"
    python3 tools/patch_wasm_mem.py "$stage/puppycad.wasm"
    mkdir -p "$output/web"
    cp -a web/. "$output/web/"
    mv "$stage/puppycad.wasm" "$output/web/puppycad.wasm"
    mv "$stage/puppycad-server" "$output/puppycad-server"
else
    # Compile trusted Flexscript kernels offline. The host resolves these
    # only beside its own executable. No ROCm installation is needed to build.
    mkdir -p "$stage/cad-kernels" "$output/cad-kernels" "$stage/kernels" "$output/kernels"
    for task in gyroid cells normals pairs slices warp; do
        "$FLEX_COMPILER" --target rdna-gfx1201 "$FLEXSCRIPT_LIB/cad/kernels/${task}_rdna.flex" \
            -o "$stage/cad-kernels/$task-v1-gfx1201.hsaco"
    done
    for task in lbm_init lbm_step lbm_reduce lbm_slice; do
        "$FLEX_COMPILER" --target rdna-gfx1201 "$FLEXSCRIPT_LIB/cad/kernels/${task}_rdna.flex" \
            -o "$stage/kernels/$task.hsaco"
    done
    # Development builds use register IR. Release builds let Clang
    # optimize the same Flexscript program as a single translation unit.
    source tools/desktop-compiler.sh
    pcad_prepare_compiler "$FLEX_COMPILER" "$pipeline"
    pcad_compile_program main.flex "$stage/puppycad" "$stage" "$output/puppycad"
    mv "$stage/cad-kernels/"*.hsaco "$output/cad-kernels/"
    mv "$stage/kernels/"*.hsaco "$output/kernels/"
    # Optional offline Creality Print checker, located relative to the binary.
    cp tools/creality_print.py "$stage/puppycad-creality.py"
    mv "$stage/puppycad-creality.py" "$output/puppycad-creality.py"
    mv "$stage/puppycad" "$output/puppycad"
    if [[ -f "$stage/puppycad.release" ]]; then
        mv "$stage/puppycad.release" "$output/puppycad.release"
    fi
    if [[ ${1:-build} == test ]]; then
        shift
        if (( $# == 0 )); then set -- tests -v; fi
        # Let flextest resolve paths and filters, including options before paths.
        suites=$("$output/flextest" --list "$@")
        if [[ $suites =~ /(web_browser|web_flexdb|embed_viz|requirements_remote|multiplayer_catalog|mcp_service)\.flex[[:space:]] ]]; then
            ./build.sh web
        fi
        # Keep socket paths short and clean up even after a failed assertion
        # or timeout, when a suite's after_all hook cannot run.
        if [[ " $* " != *" --keep-temp "* ]]; then
            test_tmp=$(mktemp -d /tmp/pcad.XXXXXXXX)
            trap 'rm -rf -- "$stage" "$test_tmp"' EXIT
            export TMPDIR="$test_tmp"
        fi
        "$output/flextest" --compiler "$FLEX_COMPILER" --timeout 360000 "$@"
    fi
fi
