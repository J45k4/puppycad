#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
build_args=()
if [[ ${1:-} == --release ]]; then
    shift
    build_args=(--target release)
fi

# Build beside the manifest, then resolve drawing paths in the caller's directory.
(
    cd -- "$repo_dir"
    "${FLEX_COMPILER:-flexscript}" build "${build_args[@]}"
)

if (( $# == 0 )); then
    set -- untitled.pcad
fi
exec "$repo_dir/workdir/flexscript/puppycad" "$@"
