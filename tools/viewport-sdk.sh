#!/usr/bin/env bash
# The viewport API postdates the 0.3.0 library bundle. Use the same checkout
# for the compiler's imports and the browser adapters shipped by the manifest.
set -euo pipefail
sdk="$PWD/flexscript"
if [[ ! -f "$sdk/libs/engine/viewport.flex" ]]; then
    echo "PuppyCAD needs a Flexscript source checkout with engine/viewport.flex in ./flexscript. See README.md." >&2
    exit 1
fi
if [[ ! -f "$sdk/libs/cad/motor-geometry.flex" ]]; then
    echo "PuppyCAD needs a Flexscript checkout with the motor analysis library at ./flexscript/libs/cad. See README.md." >&2
    exit 1
fi
mkdir -p "$2"
ln -s -- "$(realpath "$(command -v "${FLEX_COMPILER:-flexscript}")")" "$2/flexscript"
ln -s -- "$sdk"/{libs,lib,compiler,scripts,platform,tools} "$2/"
