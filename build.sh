#!/usr/bin/env bash
# Compatible shortcuts for run.sh and existing scripts. Targets live in flexscript.json.
set -euo pipefail
cd "$(dirname "$0")"
case ${1:-build} in
    build) if (( !$# )); then set -- build; fi ;;
    test) if (( $# == 1 )); then set -- test -v; fi ;;
    release) set -- build --target release ;;
    web) set -- build --target wasm32 ;;
    sdk) set -- --print-sdk ;;
    verify) if (( $# == 1 )); then set -- verify server/verified.flex --no-trusted; fi ;;
    *) echo "Usage: ./build.sh [build|release|test [path...] [options]|web|sdk|verify [file.flex ...]]" >&2; exit 2 ;;
esac
if [[ ${PUPPYCAD_NATIVE_PIPELINE:-} == linux-cxx ]]; then
    export FLEXSCRIPT_BUILD_TARGET=release
elif [[ -n ${PUPPYCAD_NATIVE_PIPELINE:-} ]]; then
    export FLEXSCRIPT_NATIVE_PIPELINE=$PUPPYCAD_NATIVE_PIPELINE
fi
exec "${FLEX_COMPILER:-flexscript}" "$@"
