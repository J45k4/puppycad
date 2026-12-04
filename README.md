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
The same executable exports existing drawings headlessly.

```sh
workdir/flexscript/puppycad --export tests/fixtures/extruded-rectangle.pcad /tmp/block.stl
```

Run `./build.sh test` for the model regressions and the headless Xvfb window suite.

The **Design** sidebar shows the parts, sketches and features in the open
file. Expand a sketch to select its geometry, or select a feature to open
its history. F3 collapses or reopens the tree.

The [editor guide](docs/flexscript-native.md) covers controls, file formats,
and headless tests. The [migration plan](docs/flexscript-migration.md)
tracks CAD parity and the Biscuit integration.
