#!/usr/bin/env bash
# Shared by the desktop and performance drivers. Source from a build
# script with a private temporary directory and the CAD library staged.
pcad_prepare_compiler() {
    pcad_compiler=$1
    pcad_pipeline=$2
    if [[ $pcad_pipeline == linux-cxx ]] && ! command -v "${CXX:-clang++}" >/dev/null; then
        printf 'The linux-cxx build requires clang++ or CXX set to a compatible compiler.\n' >&2
        return 1
    fi
}

pcad_compile_program() {
    local source=$1 binary=$2 temporary=$3
    if [[ $pcad_pipeline == linux-cxx ]]; then
        "$pcad_compiler" --target linux-cxx "$source" -o "$temporary/program.cpp"
        local cxx=${CXX:-clang++} prior=${4:-} key digest
        local flags=(-std=c++17 -O3 -fno-fast-math -ffp-contract=off -fno-math-errno)
        if [[ -n "$prior" ]]; then
            # The launcher builds on every invocation. Reuse an executable
            # only if the generated program, system headers, toolchain,
            # flags and the executable itself still match. No cached
            # compiler, library, geometry or device object is required.
            key=$(
                {
                    printf '%s\0' "$cxx" "${flags[@]}" -ldl
                    "$cxx" --version
                    "$cxx" -dumpmachine
                    "$cxx" "${flags[@]}" -E -P "$temporary/program.cpp"
                } | sha256sum | cut -d' ' -f1
            )
            if [[ -x "$prior" && -r "$prior.release" ]]; then
                cp -- "$prior" "$binary"
                digest=$(sha256sum "$binary" | cut -d' ' -f1)
                if [[ $(cat "$prior.release") == "$key $digest" ]]; then
                    printf '%s %s\n' "$key" "$digest" > "$binary.release"
                    return 0
                fi
                rm -- "$binary"
            fi
        fi
        "$cxx" "${flags[@]}" "$temporary/program.cpp" -ldl -o "$binary"
        if [[ -n "$prior" ]]; then
            digest=$(sha256sum "$binary" | cut -d' ' -f1)
            printf '%s %s\n' "$key" "$digest" > "$binary.release"
        fi
    else
        "$pcad_compiler" --native-pipeline "$pcad_pipeline" "$source" -o "$binary"
    fi
}
