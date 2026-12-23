#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")"
case ${1:-build} in
    build|test|web|verify) ;;
    *) echo "Usage: ./build.sh [build|test [path...] [flextest options]|web|verify [file.flex ...]]" >&2; exit 2 ;;
esac
output="$PWD/workdir/flexscript"
mkdir -p "$output"
stage=$(mktemp -d "$output/.build-XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT

if [[ -z ${FLEXSCRIPT_LIB:-} || -z ${FLEX_COMPILER:-} ]]; then
    rev=$(cat flexscript-sdk.rev)
    [[ "$rev" =~ ^[0-9a-f]{40}$ ]] || { echo "Invalid SDK revision" >&2; exit 1; }
    sdk="$output/sdk/$rev"
    if [[ ! -d "$sdk" ]]; then
        checkout=${FLEXSCRIPT_DIR:-"$output/checkout"}
        if ! git -C "$checkout" rev-parse --verify --quiet "$rev^{commit}" > /dev/null 2>&1; then
            printf 'Flexscript SDK %s is unavailable in %s. See the SDK setup in docs/flexscript-native.md.\n' "$rev" "$checkout" >&2
            exit 1
        fi
        mkdir -p "$output/sdk" "$stage/sdk"
        git -C "$checkout" archive "$rev" compiler vm lib libs extensions platform scripts tools | tar -x -C "$stage/sdk"
        mv -T "$stage/sdk" "$sdk" 2>/dev/null || [[ -d "$sdk" ]]
    fi
    FLEXSCRIPT_LIB=${FLEXSCRIPT_LIB:-"$sdk/libs"}
    if [[ -z ${FLEX_COMPILER:-} ]]; then
        FLEX_COMPILER="$sdk/flexscript"
        if [[ ! -x "$FLEX_COMPILER" ]]; then
            if ! FLEXSCRIPT_LIB="$sdk/libs" flexscript "$sdk/compiler/main.flex" -o "$stage/compiler" 2>/dev/null; then
                python3 - "$sdk" "$stage/bridge-sdk" <<'PY'
import re, shutil, sys
from pathlib import Path

sdk, dst = Path(sys.argv[1]), Path(sys.argv[2])
dst.mkdir(parents=True, exist_ok=True)
KEYWORDS = {"requires","ensures","reads","modifies","releases","trusted","terminates","verify","invariant","decreases"}

def skip_block(src, i):
    n, depth, quoted = len(src), 0, False
    while i < n:
        c = src[i]; i += 1
        if quoted:
            if c == '\\': i += 1
            elif c == '"': quoted = False
        elif c == '"': quoted = True
        elif c == '/' and i < n and src[i] == '/':
            while i < n and src[i] != '\n': i += 1
        elif c == '{': depth += 1
        elif c == '}':
            depth -= 1
            if depth == 0: return i
    raise RuntimeError("unterminated proof block")

def strip_annotations(src):
    out, n, i, dropping = [], len(src), 0, False
    while i < n:
        start = i
        nl = src.find('\n', i)
        line, i = (src[i:], n) if nl == -1 else (src[i:nl], nl + 1)
        kept = True
        if dropping:
            kept = False
            if line.endswith(';'): dropping = False
        else:
            s = line.lstrip(' \t')
            m = re.match(r'[A-Za-z0-9_]+', s)
            word = m.group(0) if m else ''
            rest = s[len(word):].lstrip(' \t') if word else ''
            if (word == 'proof' and rest.startswith('{')) or (word in ('lemma', 'spec') and (rest.startswith('fn ') or rest.startswith('fn\t'))):
                i = skip_block(src, start)
                while i < n and src[i] in ' \t\r': i += 1
                if i + 1 < n and src[i:i+2] == '//':
                    while i < n and src[i] != '\n': i += 1
                if i < n and src[i] == '\n': i += 1
                kept = False
            elif word in KEYWORDS:
                kept = False
                if not line.endswith(';'): dropping = True
        if kept: out.append(line + '\n')
    return ''.join(out)

for d in ("lib", "libs", "extensions", "platform", "scripts"):
    (dst / d).symlink_to(sdk / d)
for d in ("compiler", "vm"):
    shutil.copytree(sdk / d, dst / d)
    for path in (dst / d).rglob("*.flex"):
        path.write_text(strip_annotations(path.read_text()))
PY
                FLEXSCRIPT_LIB="$sdk/libs" flexscript "$stage/bridge-sdk/compiler/main.flex" -o "$stage/bridge"
                FLEXSCRIPT_LIB="$sdk/libs" "$stage/bridge" "$sdk/compiler/main.flex" -o "$stage/compiler"
            fi
            mv "$stage/compiler" "$FLEX_COMPILER"
        fi
    fi
fi
export FLEXSCRIPT_LIB FLEX_COMPILER
sdk_root=$(cd "$FLEXSCRIPT_LIB/.." && pwd)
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

# The pinned CAD library can leave a stale JSON tail when removing a final
# field. Subsequent options (e.g. flip after symmetric) must survive saving.
for sibling in extensions platform scripts tools; do
    [[ ! -d "$sdk_root/$sibling" ]] || ln -s "$sdk_root/$sibling" "$stage/$sibling"
done
cp -aL "$sdk_root/lib" "$stage/lib"
cp -aL "$FLEXSCRIPT_LIB" "$stage/libs"
if grep -Fq 'if m_eq(load64(field+32),key) {store64(link,load64(field+24));return 1;}' "$stage/libs/cad/project-history.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/cad-json-tail.patch
fi
# Large PCAD documents contain hundreds of thousands of short keys. The
# pinned parser retains a 1 KiB response buffer for every unescaped string.
if grep -Fq 'j_source+j_pos)!=34 {j_error=1;return "";}j_pos=j_pos+1;let b=m_buffer();' "$stage/libs/json/tree.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/json-plain-strings.patch
fi
# The history walker writes a JSON array, including its tail at byte 40.
if grep -Fq 'pc_walk_features(part,sources,cg_array());' "$stage/libs/cad/author.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/cad-sketch-status.patch
fi
# The 5 m bounds change also scaled two dimensionless chamfer weights.
# Keep them at 0.5 so normalizing the cut plane cannot overflow.
if grep -Fq "cet_slice_plane(a,b,5000000000,5000000000,setback,0)" "$stage/libs/cad/project-edge.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/cad-curved-chamfer.patch
fi
# A motor holds a slider at a commanded distance, including while its parent rotates.
if ! grep -Fq 'j_get(mate,"electricDrive")' "$stage/libs/cad/project-assembly.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/cad-driven-slide.patch
fi
# Resolve a world-driven first occurrence before using its saved pose.
if grep -Fq 'let first=cg_at(instances,0);if !load64(first+24)' "$stage/libs/cad/project-assembly.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/cad-world-drive.patch
fi
# A drag commit resolves both connector references for every assembly mate.
if grep -Fq 'let ca=pc_connector(data,a);let cb=pc_connector(data,b);' "$stage/libs/cad/project-assembly.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/cad-connector-index.patch
fi
# Index append-only pose and mate rows for repeated solves on a large assembly.
if grep -Fq 'fn pc_connector_bucket(index,id)' "$stage/libs/cad/project-assembly.flex" && grep -Fq 'ca_find(seen,id)' "$stage/libs/cad/project-assembly.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/cad-pose-index.patch
fi
# Keep detailed assemblies within the weld work budget and stream the same
# local vertex numbering through a shared 3MF scratch table.
if grep -Fq 'cg_mesh_bins=m_take(4096*8)' "$stage/libs/cad/mesh.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/cad-xl-assembly.patch
fi
# A closed triangulated shell typically needs about two faces per vertex.
if grep -Fq 'cg_triangle_limit=250000;' "$stage/libs/cad/project-assembly.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/cad-xl-triangles.patch
fi
# Mesh and playback bounds must cover the SDK's full 5 m coordinate range.
if grep -Fq 'let minimum=cg_v(500000001,' "$stage/libs/cad/mesh.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/cad-assembly-bounds.patch
fi
# Spatial-hash faceted vertex checks and fast-path closed triangle meshes.
if ! grep -Fq 'fn cf_cell(' "$stage/libs/cad/faceted.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/cad-fast-faceted.patch
fi
# Support hollow pipe sweeps (innerDiameterMm / wallMm) and smoother corner bends.
if ! grep -Fq 'innerDiameterMm' "$stage/libs/cad/project.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/cad-hollow-pipe-sweep.patch
fi
# Add quaternion+translation rigid-body mode (moving==3) to studio vertex shaders.
if ! grep -Fq '(sw_v3 == 3)' "$stage/libs/render/shaders-compiled.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/render-studio-rigid-quat.patch
fi
# Promote JSON encoding buffers above 6 MiB to the 32 MiB CAD file block.
if ! grep -Fq 'm_reserve_cad_file' "$stage/libs/json/tree.flex"; then
    patch --silent --forward -d "$stage/libs" -p1 < patches/json-xl-encode.patch
fi
FLEXSCRIPT_LIB="$stage/libs"
if [[ ${1:-build} == verify ]]; then
    shift
    if (( $# == 0 )); then set -- server/verified.flex --no-trusted; fi
    "$FLEX_COMPILER" verify "$@"
elif [[ ${1:-build} == web ]]; then
    if ! patch --silent --reverse --dry-run --force -d "$stage/lib" -p1 < patches/wasm-ffi-words.patch >/dev/null 2>&1; then
        patch --silent --forward -d "$stage/lib" -p1 < patches/wasm-ffi-words.patch
    fi
    if ! patch --silent --reverse --dry-run --force -d "$stage/lib" -p1 < patches/wasm-no-hsa-callbacks.patch >/dev/null 2>&1; then
        patch --silent --forward -d "$stage/lib" -p1 < patches/wasm-no-hsa-callbacks.patch
    fi
    if ! patch --silent --reverse --dry-run --force -d "$stage/libs" -p1 < patches/wasm-no-wayland-callbacks.patch >/dev/null 2>&1; then
        patch --silent --forward -d "$stage/libs" -p1 < patches/wasm-no-wayland-callbacks.patch
    fi
    "$FLEX_COMPILER" --target wasm32 main.flex -o "$stage/puppycad.wasm"
    python3 tools/patch_wasm_mem.py "$stage/puppycad.wasm"
    "$FLEX_COMPILER" --native-pipeline direct server/web-server.flex -o "$stage/puppycad-server"
    mkdir -p "$output/web"
    cp -a web/. "$output/web/"
    mv "$stage/puppycad.wasm" "$output/web/puppycad.wasm"
    mv "$stage/puppycad-server" "$output/puppycad-server"
else
    "$FLEX_COMPILER" --native-pipeline direct main.flex -o "$stage/puppycad"
    mv "$stage/puppycad" "$output/puppycad"
    if [[ -d "$stage/libs/cad/kernels" ]]; then
        mkdir -p "$output/kernels"
        for k in lbm_init lbm_step lbm_reduce lbm_slice; do
            if [[ -f "$stage/libs/cad/kernels/${k}_rdna.flex" ]]; then
                "$FLEX_COMPILER" --target rdna-gfx1201 "$stage/libs/cad/kernels/${k}_rdna.flex" -o "$stage/${k}.hsaco"
                mv "$stage/${k}.hsaco" "$output/kernels/${k}.hsaco"
            fi
        done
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
