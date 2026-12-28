#!/usr/bin/env bash
# Sourced by build.sh. The SDK and compiler must come from the same sources.
# Keep the selected checkout read-only, including during compiler bootstrap.
pcad_sdk() {
    local output=$1 stage=$2 mode=$3 checkout rev sdk source key suffix=
    local dirs=(compiler vm lib libs extensions platform scripts tools)
    # The full editor, including vehicles and the slicer, exceeds 2,048
    # globals and 131,072 native IR calls. Cache its compiler separately
    # from the standalone SDK and rebuild it when the patch changes.
    if [[ $mode != sdk && -z ${FLEX_COMPILER:-} ]]; then
        suffix="-app-$(sha256sum patches/compiler-capacity.patch | cut -d' ' -f1)"
    fi
    if [[ -n ${FLEXSCRIPT_LIB:-} ]]; then
        # A development checkout can contain uncommitted changes. Snapshot all
        # SDK inputs together so a compiler never outlives its corresponding code.
        source=$(realpath -e "$FLEXSCRIPT_LIB/..")
        if [[ -n ${FLEX_COMPILER:-} ]]; then
            sdk=$source
        else
            tar -C "$source" --sort=name --mtime=@0 --owner=0 --group=0 -cf "$stage/sdk.tar" "${dirs[@]}"
            key=$(sha256sum "$stage/sdk.tar" | cut -d' ' -f1)
            sdk="$output/sdk/local-$key$suffix"
            if [[ ! -d $sdk ]]; then
                mkdir "$stage/sdk"
                tar -C "$stage/sdk" -xf "$stage/sdk.tar"
            fi
        fi
    else
        rev=$(cat flexscript-sdk.rev)
        [[ $rev =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid SDK revision" >&2; return 1; }
        sdk="$output/sdk/$rev$suffix"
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
        if [[ -n $suffix ]] && grep -Fq 'global_count >= 2048' "$stage/sdk/compiler/main.flex"; then
            patch --silent --forward --fuzz=0 -p1 -d "$stage/sdk/compiler" < patches/compiler-capacity.patch
        fi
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

# The application also needs changes from PuppyCAD that postdate the shared
# CAD library. Keep them out of the selected checkout and the SDK cache.
pcad_stage_app_sdk() {
    local source=$1 dest=$2 sibling
    mkdir -p "$dest"
    cp -aL "$source/lib" "$source/libs" "$dest/"
    # A launcher or web build invoked by flextest inherits this SDK. Preserve
    # compiler identity so it uses the same native pipeline as the first build.
    for sibling in compiler vm extensions platform scripts tools flexscript; do
        [[ ! -e "$source/$sibling" ]] || ln -s "$source/$sibling" "$dest/$sibling"
    done
    export FLEXSCRIPT_LIB="$dest/libs"
    local apply=(patch --silent --forward --fuzz=0 -d "$FLEXSCRIPT_LIB" -p1)
    if ! grep -Fq 'global pc_extended_xl=' "$FLEXSCRIPT_LIB/cad/project-assembly.flex"; then
        "${apply[@]}" < patches/cad-xl-triangles.patch
    fi
    if ! grep -Fq 'fn cf_cell(' "$FLEXSCRIPT_LIB/cad/faceted.flex"; then
        "${apply[@]}" < patches/cad-fast-faceted.patch
    fi
    if ! grep -Fq 'innerDiameterMm' "$FLEXSCRIPT_LIB/cad/project.flex"; then
        "${apply[@]}" < patches/cad-hollow-pipe-sweep.patch
    fi
    # Keep orthographic zoom independent of clipping and picking depth in both builds.
    if ! grep -Fq 'fn render__orbit_eye_distance(' "$FLEXSCRIPT_LIB/render/view.flex"; then
        "${apply[@]}" < patches/render-ortho-depth.patch
    fi
    if ! grep -Fq '(sw_v3 == 3)' "$FLEXSCRIPT_LIB/render/shaders-compiled.flex"; then
        "${apply[@]}" < patches/render-studio-rigid-quat.patch
    fi
    if ! grep -Fq 'm_reserve_file(b,33554432)' "$FLEXSCRIPT_LIB/json/tree.flex"; then
        "${apply[@]}" < patches/json-xl-encode.patch
    fi
}
