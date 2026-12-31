# PuppyCAD

PuppyCAD is a native Flexscript CAD editor for a single `.pcad`, `.pcad.ir` or `.json` file. The application
starts at [main.flex](main.flex). Its window, viewport and editing tools live in
[src/](src/). The editor and Biscuit share the CAD solver and manufacturing code
from Flexscript's `libs/cad/`. The 3D viewport uses Flexscript's retained
scene engine and draws the CAD tools over its colour and depth buffers.

## Build and run

Install [Flexscript 0.3.0](https://github.com/J45k4/flexscript/blob/0.3.0/docs/upgrade.md#installing-030)
on Linux x86-64 and put its `bin` directory on your PATH. The editor also
requires the companion [Flexscript source](https://github.com/J45k4/flexscript)
under the ignored `./flexscript/` directory. The installed 0.3.0 libraries
predate the retained viewport and motor analysis APIs. The build uses the
local sources and leaves your installed SDK unchanged.

On a fresh PuppyCAD checkout, run these commands from the project root
to use the same Flexscript revision as CI.

```sh
git clone --filter=blob:none --no-checkout https://github.com/J45k4/flexscript.git flexscript
git -C flexscript switch --detach 64df3cdfbcb7d827b8180c34619f192392c8aeb9
```

[flexscript.json](flexscript.json) defines the editor, ten GPU kernels,
browser app, server and tests. Run these commands from the project root.

```sh
test -f flexscript/libs/engine/viewport.flex
test -f flexscript/libs/cad/motor-geometry.flex
flexscript build
flexscript test
flexscript build --target wasm32
./run.sh drawing.pcad
```

For faster geometry builds on Linux x86-64, build the optimized editor with
`flexscript build --target release` or launch it with `./run.sh --release drawing.pcad`.
The [release build](docs/hybrid-compute.md#development-and-release-builds)
uses Clang and takes longer to compile the first time.

The launcher builds and opens the native editor. Running `./run.sh` with no
arguments opens `untitled.pcad` in the current directory. New `.pcad` files
default to the compact binary container. Choose `.pcad.ir` for Git or `.json`
for JSON. PuppyCAD detects legacy JSON drawings and Biscuit standalone
documents on open. Ctrl+S writes the current format back to disk.
The same executable edits, queries, exports and renders these files headlessly.
`--render` and `--project FILE render` use EGL OpenGL without a window or Xvfb.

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

## Switch the 3D lighting

Use **Design** or **Studio** just below **Views** in the top right of the
desktop or browser viewport. Design uses a dark canvas and a single sun.
Studio adds softbox reflections, shadows and a light canvas. The controls
change the lighting in place. You keep the camera, selected part, isolated
parts, section planes and motion pose. Both modes use the full CAD mesh.

Use `--design` or `--studio` on a render, live screenshot or recording to
override the lighting for that capture. The [standalone viewer](tools/pack_t3_viz.py)
has a **Studio** toggle and keeps its chosen background in either mode.

## Shape a solid

Use the [native solid tools](docs/solid-tools.md) to create a clearance
cutter for a sliding part, repair an indexed mesh, simplify or refine a
surface, build a hull or gyroid, or bend and twist a body. The project
retains the operations in its feature history.

Native builds use [automatic CPU and GPU selection](docs/hybrid-compute.md)
for supported geometry batches. Run `workdir/flexscript/puppycad --compute-info`
to check the local device and installed kernels.

## Preview a print

Press **Ctrl+Shift+P** or choose **Slice** to play through a build. In an
assembly, right-click an occurrence and choose **Slice part**. Switch between
**3D** and **Layer** to inspect walls, fill, skin and overhangs. Choose
**Bed only** or **Everywhere** under **Supports**. The **Roof** button
jumps to the top of the first support. Press **S** to compare with supports off.

```sh
./run.sh --slicer tests/fixtures/face-sketch.pcad --supports --layer 24
workdir/flexscript/puppycad --project tests/fixtures/face-sketch.pcad slice --supports --bed-only --all-layers
workdir/flexscript/puppycad --project tests/fixtures/assembly.pcad slice --all-parts --printer k1-max
```

The generic preview runs locally. On a Linux machine configured for a K1 Max,
choose **K1 Max** and **Check in Creality Print** to run an offline slice
with saved presets. No job is sent to a printer.
See [Slicer simulation and printability checks](docs/slicer.md) for the controls,
machine requirements and limits of each result.

## Version a design with Git

Choose **Save → Save as text IR (.pcad.ir)** or run `--ir`. You can edit the
[text project](examples/arm.pcad.ir) directly in PuppyCAD. IDs and names
identify records, and changing a dimension leaves neighboring lines alone.

```sh
cad=workdir/flexscript/puppycad
"$cad" --ir drawing.pcad drawing.pcad.ir
"$cad" --project drawing.pcad.ir status
"$cad" --pack drawing.pcad.ir workdir/drawing.pcad
```

See [PCAD text IR for Git](docs/pcad-ir.md) for merge checks, the OpenCar
example and readable diffs of existing binary files.

## Tests

Run `flexscript test` to build the editor and run the regression
suites with the selected SDK's `flextest`. The suites cover models, headless
windows, rendering, physics, electronics, MCP, storage and browser editing.
See the [test guide](docs/flexscript-native.md#regression-tests) for Linux
dependencies, Chromium, and optional hardware projects and STEP validation.

```sh
flexscript test --list
flexscript test tests/capture_render.flex tests/physics_sim.flex -v
flexscript test tests/window --filter sketch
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
of steering, rolling, door travel and the four [electric windows](docs/product-requirements.md#electric-slides).
Each pane must lower and return under its own control while the other panes stay closed.

Use [mechanical checks](docs/mechanical-checks.md) to find collisions and small
gaps between poses. The [OpenCar geometry example](examples/opencar-geometry.requirements.json)
also checks a door moving with its window, physical joint specifications,
tolerances, assembly and service paths, tool access, pinch points and ground
clearance. Its dimensions are example design targets.

Generate [involute spur gear profiles](docs/gear-profiles.md) with
`--gear-profile`. Check [bearing fits and axial assembly paths](docs/mechanical-checks.md#axial-assembly-and-bearing-fits)
against the saved 3D geometry before closing a housing.

Open **MRC → Motor** or right-click an assembly occurrence and choose
**Analyse motor**. The [motor analysis guide](docs/motor-analysis.md)
covers the coupled drive simulation, CAD measurements, individual checks,
and a replay of Shepherd's left-knee squat demand.

## Local designs

Keep product files in a separate Git checkout under `designs/`. PuppyCAD
ignores that path, including when it is a symlink. If you already have a
checkout next to PuppyCAD and the local path is free, link it once from
the PuppyCAD root.

```sh
ln -s ../designs designs
```

The [arm example](examples/arm.pcad.ir) ships with PuppyCAD. The following
walkthrough and [OpenCar integration tests](docs/flexscript-native.md#optional-integration-data)
use the optional files under `designs/opencar/`.

Open `OpenCar-EV1.pcad.ir` and choose **Views → Cockpit** to inspect the cabin or **Views → Outside**
to return to the whole vehicle. The open-door and camping files include
dedicated doorway and bed views. You can also inspect the wheel bolts,
bearings, splined shafts and suspension mounts.
The example includes exploded views, two staged wheel builds and checks
that trace the connections from the drive outputs to the tires and from
the tires to the floor. The full car still has open clearance findings.

Press **F5** in an assembly to enter [View mode](docs/flexscript-native.md#view-mode).
For OpenCar, choose **Switches** and click a rocker to move its window.
Click a door handle to operate the hinge. Press **S** on the EV-1 or
rolling chassis to open the [suspension simulator](docs/vehicle-dynamics.md).
Select **Speed bump** and **Play**, or inspect a corner under **Link view**.
Choose **Full lock** to see the [Ackermann linkage](docs/vehicle-dynamics.md#ackermann-steering)
turn the inside wheel farther than the outside wheel as the suspension moves.
Compare **EPS park** and **EPS off** to see how [electric steering](docs/vehicle-dynamics.md#electric-power-steering)
changes the effort at the wheel. **EPS cut** interrupts the motor during a hold.
From View mode choose **Drive** (**D**) to [drive the slalom](docs/vehicle-dynamics.md#driving-the-slalom).
Hold **W** to accelerate, **A / D** to steer and **S** to brake.
**G** runs the five-gate demonstration. A driving input takes over immediately.
**E** cuts steering assist for the rest of the run. **R** resets the car and controller.
**Esc** exits the study. A second **Esc** returns to the editor
and discards the preview. To open directly in View mode, run

```sh
./run.sh --view-mode designs/opencar/OpenCar-EV1.pcad.ir
```

## WebAssembly, WebGPU / WebGL2 & FlexDB Server

PuppyCAD also compiles to WebAssembly (`--target wasm32`) and runs in the browser on **WebGPU** (default when supported) or **WebGL2**, using SetaScript shaders compiled to WGSL / GLSL ES 300 in Flexscript's `libs/render/` (with zero raw OpenGL or inline GLSL in PuppyCAD `src/`). It includes dual storage (**Browser IndexedDB** for offline local projects and **Server FlexDB** via the native Flexscript HTTP server):

```sh
flexscript build --target wasm32
workdir/flexscript/puppycad-server --port 8080 --db workdir/puppycad.flexdb --seed untitled.pcad
```

Open `http://127.0.0.1:8080` in a WebGPU- or WebGL2-capable browser. Use the top-right menu button to switch between **Browser (IndexedDB)** and **Server (FlexDB)**, switch between **WebGPU** and **WebGL2** (or pass `?backend=webgpu` / `?backend=webgl2`), sync/copy projects between storage backends, or import/download `.pcad` files. Run `flexscript test tests/web_flexdb.flex tests/web_browser.flex -v` to verify FlexDB persistence and headless Chromium rendering on both WebGL2 and WebGPU.

The **Design** sidebar shows the parts, sketches and features in the open
file. Expand a sketch to select its geometry, or select a feature to open
its history. F3 collapses or reopens the tree.

The [editor guide](docs/flexscript-native.md) covers controls, file formats,
and headless tests. The [migration plan](docs/flexscript-migration.md)
tracks CAD parity and the Biscuit integration.
