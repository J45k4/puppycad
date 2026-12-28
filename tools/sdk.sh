#!/usr/bin/env bash
# Sourced by build.sh. The SDK and compiler must come from the same sources.
# Keep the selected checkout read-only, including during compiler bootstrap.
pcad_sdk() {
    local output=$1 stage=$2 checkout rev sdk source key
    local dirs=(compiler vm lib libs extensions platform scripts tools)
    if [[ -n ${FLEXSCRIPT_LIB:-} ]]; then
        # A development checkout can contain uncommitted changes. Snapshot all
        # SDK inputs together so a compiler never outlives its corresponding code.
        source=$(realpath -e "$FLEXSCRIPT_LIB/..")
        if [[ -n ${FLEX_COMPILER:-} ]]; then
            sdk=$source
        else
            tar -C "$source" --sort=name --mtime=@0 --owner=0 --group=0 -cf "$stage/sdk.tar" "${dirs[@]}"
            key=$(sha256sum "$stage/sdk.tar" | cut -d' ' -f1)
            sdk="$output/sdk/local-$key"
            if [[ ! -d $sdk ]]; then
                mkdir "$stage/sdk"
                tar -C "$stage/sdk" -xf "$stage/sdk.tar"
            fi
        fi
    else
        rev=$(cat flexscript-sdk.rev)
        [[ $rev =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid SDK revision" >&2; return 1; }
        sdk="$output/sdk/$rev"
        if [[ ! -d $sdk ]]; then
            checkout=${FLEXSCRIPT_DIR:-"$output/checkout"}
            if ! git -C "$checkout" rev-parse --verify --quiet "$rev^{commit}" >/dev/null 2>&1; then
                printf 'Flexscript SDK %s is unavailable in %s. See docs/flexscript-native.md.\n' "$rev" "$checkout" >&2
                return 1
            fi
            mkdir "$stage/sdk"
            git -C "$checkout" archive "$rev" "${dirs[@]}" | tar -x -C "$stage/sdk"
        fi
    fi
    if [[ -d "$stage/sdk" ]]; then
        mkdir -p "$output/sdk"
        mv -T "$stage/sdk" "$sdk" 2>/dev/null || [[ -d "$sdk" ]]
    fi
    if [[ ! -f $sdk/libs/cad/solid-tools.flex || ! -f $sdk/lib/hsa.flex ||
          ! -f $sdk/platform/wasm/libs/cad/hybrid.flex || ! -f $sdk/platform/wasm/lib/ffi-words-call.flex ||
          ! -f $sdk/compiler/linux-cxx.flex ]]; then
        printf 'SDK %s lacks the integrated CAD, compiler or WebAssembly sources. Set FLEXSCRIPT_LIB=/path/to/flexscript/libs. See docs/flexscript-native.md.\n' "$sdk" >&2
        return 1
    fi
    export FLEXSCRIPT_LIB="$sdk/libs"
    if [[ -z ${FLEX_COMPILER:-} ]]; then
        FLEX_COMPILER="$sdk/flexscript"
        if [[ ! -x $FLEX_COMPILER ]]; then
            # The SDK's own bootstrap knows which verification annotations
            # to erase for older release compilers such as 0.0.6.
            (
                cd "$sdk"
                flexscript scripts/bootstrap.flex -o "$stage/bootstrap"
                "$stage/bootstrap" --emit-core-source "$stage/core.flex"
                flexscript "$stage/core.flex" -o "$stage/seed"
                "$stage/seed" --native-pipeline direct compiler/main.flex -o "$stage/compiler"
            ) >&2
            mv "$stage/compiler" "$FLEX_COMPILER"
        fi
    fi
    export FLEX_COMPILER
}
