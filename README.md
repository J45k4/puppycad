# PuppyCAD

PuppyCAD is a native Flexscript CAD editor for a single `.pcad` or `.json` file. The application
starts at [main.flex](main.flex). Its window, viewport and editing tools live in
[src/](src/). The editor and Biscuit share the CAD solver and manufacturing code
from Flexscript's `libs/cad/` and generic 3D utilities from `libs/render/`.

## Build and run

Set up the [local Flexscript SDK checkout](docs/flexscript-native.md#build-and-run)
under `workdir/flexscript/checkout` and put the `flexscript` bootstrap compiler
on your PATH. Then run from the repository root.

```sh
./run.sh drawing.pcad
```

The launcher builds and opens the native editor. Running `./run.sh` with no
arguments opens `untitled.pcad` in the current directory. New `.pcad` files
default to the compact binary container format, while `.json` (and `.pcad.json`)
files write plain JSON; existing JSON `.pcad` files and Biscuit standalone
documents are auto-detected on open. Ctrl+S saves to that path.
The same executable edits, queries, exports, or renders `.pcad` / `.json` files headlessly from the CLI (`--render` and `--project FILE render` use headless EGL OpenGL with no Xvfb or window required):

```sh
workdir/flexscript/puppycad --project drawing.pcad status
workdir/flexscript/puppycad --project drawing.pcad query --bom --pcb --mrc --sweep
workdir/flexscript/puppycad --project drawing.pcad apply ops.json
workdir/flexscript/puppycad --project drawing.pcad render workdir/render.png --studio --grid --dims --no-planes --fit
workdir/flexscript/puppycad --project drawing.pcad render workdir/mrc.png --mrc-overlay --fit
workdir/flexscript/puppycad --export tests/fixtures/extruded-rectangle.pcad /tmp/block.stl
workdir/flexscript/puppycad --render tests/fixtures/assembly.pcad workdir/turntable.gif --studio --grid --dims --no-planes --frames 36 --fps 24 --fit
workdir/flexscript/puppycad --simulate model.pcad --animation PhysicsDrive --duration 3200
```

## Tests

Run `./build.sh test` to build the editor and run the Flexscript regression
suites with the pinned SDK's `flextest`. The suites cover models, headless
windows, rendering, physics, electronics, MCP, storage and browser editing.
See the [test guide](docs/flexscript-native.md#regression-tests) for Linux
dependencies, Chromium, and optional hardware projects and STEP validation.

```sh
./build.sh test --list
./build.sh test tests/capture_render.flex tests/physics_sim.flex -v
./build.sh test tests/window --filter sketch
```

## Product requirements for agents

Write [product rules](docs/product-requirements.md) before the first sketch.
An agent can check each candidate, edit the failing parts, and repeat until
every rule passes. Rules can require parts to exist, exercise rotation and
return travel, run mechanical checks, and account for every BOM unit.

```sh
cad=workdir/flexscript/puppycad
"$cad" --validate-requirements examples/arm.requirements.json
"$cad" --project tests/fixtures/assembly.pcad check-requirements examples/arm.requirements.json
"$cad" --project tests/fixtures/assembly.pcad query --bom-usage
```

Start the agent's MCP server with `--mcp --requirements product.requirements.json`
to hold the criteria fixed and get a new report with every successful edit batch.
See [the OpenCar example](examples/opencar.requirements.json) for separate checks
of steering, rolling, door travel, and the parts that should move together.

## WebAssembly, WebGPU / WebGL2 & FlexDB Server

PuppyCAD also compiles to WebAssembly (`--target wasm32`) and runs in the browser on **WebGPU** (default when supported) or **WebGL2**, using SetaScript shaders compiled to WGSL / GLSL ES 300 in Flexscript's `libs/render/` (with zero raw OpenGL or inline GLSL in PuppyCAD `src/`). It includes dual storage (**Browser IndexedDB** for offline local projects and **Server FlexDB** via the native Flexscript HTTP server):

```sh
./build.sh web
workdir/flexscript/puppycad-server --port 8080 --db workdir/puppycad.flexdb --seed untitled.pcad
```

Open `http://127.0.0.1:8080` in a WebGPU- or WebGL2-capable browser. Use the top-right menu button to switch between **Browser (IndexedDB)** and **Server (FlexDB)**, switch between **WebGPU** and **WebGL2** (or pass `?backend=webgpu` / `?backend=webgl2`), sync/copy projects between storage backends, or import/download `.pcad` files. Run `./build.sh test tests/web_flexdb.flex tests/web_browser.flex -v` to verify FlexDB persistence and headless Chromium rendering on both WebGL2 and WebGPU.

The **Design** sidebar shows the parts, sketches and features in the open
file. Expand a sketch to select its geometry, or select a feature to open
its history. F3 collapses or reopens the tree.

The [editor guide](docs/flexscript-native.md) covers controls, file formats,
and headless tests. The [migration plan](docs/flexscript-migration.md)
tracks CAD parity and the Biscuit integration.
