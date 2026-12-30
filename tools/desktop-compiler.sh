#!/usr/bin/env bash
# Link the linux-cxx target. Reuse an executable only if its own digest,
# the generated code, system headers, toolchain and flags still match.
set -euo pipefail
source_file=$1
binary=$2
prior=$3
cxx=${CXX:-clang++}
flags=(-std=c++17 -O3 -fno-fast-math -ffp-contract=off -fno-math-errno)
key=$(
    {
        printf '%s\0' "$cxx" "${flags[@]}" -ldl
        "$cxx" --version
        "$cxx" -dumpmachine
        "$cxx" "${flags[@]}" -E -P "$source_file"
    } | sha256sum | cut -d' ' -f1
)
if [[ -x "$prior" && -r "$prior.release" ]]; then
    cp -- "$prior" "$binary"
    digest=$(sha256sum "$binary" | cut -d' ' -f1)
    if [[ $(cat "$prior.release") == "$key $digest" ]]; then
        printf '%s %s\n' "$key" "$digest" > "$binary.release"
        exit 0
    fi
    rm -- "$binary"
fi
"$cxx" "${flags[@]}" "$source_file" -ldl -o "$binary"
digest=$(sha256sum "$binary" | cut -d' ' -f1)
printf '%s %s\n' "$key" "$digest" > "$binary.release"
