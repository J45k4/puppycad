#!/usr/bin/env bash
set -euo pipefail

repo_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
if [[ ${1:-} == --release ]]; then
    shift
    "$repo_dir/build.sh" release
else
    "$repo_dir/build.sh"
fi

if (( $# == 0 )); then
    set -- untitled.pcad
fi
exec "$repo_dir/workdir/flexscript/puppycad" "$@"
