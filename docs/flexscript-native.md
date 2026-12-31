# Native Flexscript editor

The editor opens a single `.pcad`, `.pcad.ir` or `.json` file in PuppyCAD v4 or Biscuit standalone schema version 1 per window on Linux, or in the browser via WebAssembly (`--target wasm32`) on **WebGPU** or **WebGL2** (`?backend=webgpu` / `?backend=webgl2`). Its shared 3D view & orbit camera controller (`libs/render/view.flex`), view-cube math, backend-neutral render state/draw APIs, and typed SetaScript (`.seta`) shaders (compiled to GLSL 450, GLSL ES 300, and WGSL) live upstream in Flexscript's `libs/render/`, leaving zero raw OpenGL or inline GLSL in `src/`.

For geometry acceleration, see [hybrid CAD compute](hybrid-compute.md).
The global `--compute auto|cpu|gpu` option controls geometry batches
independently of the viewport renderer.

For agents and documentation, PuppyCAD also supports **clean GUI-free 3D capture and animation recording** with toggleable overlays (`--clean`, `--studio`, `--grid`, `--planes` / `--no-planes`, `--sketches` / `--no-sketches`, `--dims`) via:
- Standalone CLI: `puppycad --project FILE status|inspect|query|route-cables|check-requirements|measure|apply|set-doc|render|screenshot|simulate|analyze|slice|export|export-fab [ARGS...]` and `puppycad --render INPUT.pcad OUT.png|OUT.gif|OUT.mp4|OUTDIR [OPTIONS]` (renders headlessly via `libEGL.so.1` surfaceless pbuffer with no Xvfb/SDL required; pass `--window` to open a visible window or `--width`/`--height` to set dimensions).
- Live bridge & MCP: `puppycad --live screenshot` / `--live record` and MCP tools `cad_screenshot` / `cad_record` (supporting turntable yaw sweeps, assembly motion clips via `--animation NAME`, single-frame animation sampling via `--at MS`, and native multi-pane HUD compositing via `--hud SPEC.json`).
- Native Capture HUD (`--hud PATH_OR_JSON`, `--at MS`): renders 1–4 synchronized 3D panes directly inside Flexscript (`src/capture-hud.flex`) without external Python/Pillow post-processing. Each pane supports its own camera (`view`, `yaw`, `pitch`, `roll`, `zoom`, `pan`, `orthographic`, `fit`), optional secondary `project` file, `only`/`hide` visibility filters matching instance ID/name/part, color `legend` chips, and `footerLeft`/`footerRight` captions. Top-level fields configure `title`, `width`/`height` (default `1280×720`), `theme` (`"light"` or `"dark"`), `fps`, `gifFps`/`gifWidth`, `animation`, live `telemetry` cards bound to solved `mateId` angles (`min`, `max`, `decimals`, `unit`, `showTurns`, `turnsSuffix`, `accent`, `trackBg`, `subtitle`), and multi-segment `timeline` sweeps/holds (`fromMs`/`toMs`/`atMs`, `frames`, `badge`, `badgeColor`, `flowPrefix`, `flowSteps`, `subtitle`). See [physical telemetry channels](vehicle-dynamics.md#capture) for vehicle clips.
- Browser menu: **Capture 3D → PNG** and **Turntable (.webm)** in the top-right menu.

For CPU-intensive CAD workloads, [build the optimized desktop application](hybrid-compute.md#development-and-release-builds)
with `flexscript build --target release` or launch it with `./run.sh --release drawing.pcad`.
The release target uses the same Flexscript
geometry code and GPU kernels as the development build.

Use `./run.sh drawing.pcad` to build and open a file, or `./run.sh` to open
`untitled.pcad` in the current directory. New `.pcad` files default to the
compact chunked binary container (`PCAD` magic). Choose [PCAD text IR](pcad-ir.md)
for Git by naming a file `.pcad.ir`, or use `.json` or `.pcad.json` for JSON.
PuppyCAD detects existing JSON `.pcad` files and keeps their format on save.
If a v4 drawing contains several top-level parts or assemblies, **Next item** or F6
switches between them inside the same window. Save remembers the selection.

**New part** (Shift+N) adds a clean part containing only its default reference planes (**Top**, **Front**, **Right**) with no automatic empty sketch. Click **New sketch** (`Shift+S`) or click/right-click any reference plane (in the Design tree or directly in the 3D viewport during plane selection) to start a sketch.
**New assembly** (Shift+A) adds an empty assembly to that file. In an
assembly, click **Part** or press P to choose a part from the drawing.
**Insert** or I places an instance. Repeated insertions reference the same
part and receive distinct instance IDs. Undo removes one insertion at a time.

A detailed v4 assembly can set `data.meshBudget` to `"large"` for up to
100,000 triangles (131,072 with smooth circles) and 65,536 vertices, or
`"xl"` for up to 1,048,576 triangles and 524,288 vertices. These are geometry
budgets. If extra viewport circle segments exceed a triangle or vertex
limit, the editor retries the assembly using its authored segments. A model
that still exceeds the limit follows the usual read-only recovery path.
The viewport supports face, edge and corner picking across the full XL mesh.
On each rebuild the viewport resolves colors and materials once per body
and shares them with the hover cache. An occurrence can override either
property independently of the source part. Queries use the same lookup.
When solving a large assembly, PuppyCAD builds temporary indexes of
instance, mate and connector IDs. Committing a door drag can then resolve
the hinge and all its followers without scanning the full parts list for
each endpoint. A new solve rebuilds the indexes after edits or undo.
In an XL animation sweep, the solver can reuse the solved positions of
an idle branch with passive joints while a separate grounded branch moves.
This requires unchanged connectors, stationary endpoints and no unresolved
drive on the idle branch. Otherwise PuppyCAD solves the free joints again.
Both paths check the same solids, cables and motion intervals.
Hover, selection and mate snapping use the actual solid vertex count to
distinguish solid corners from sketch points.
It releases the temporary edge and normal tables after each
rebuild. Large meshes get a larger vertex lookup table with the same
100 nm weld tolerance. XL assembly exports have dedicated buffers of
32 MiB for 3MF and 64 MiB for STEP. XL CAD/PCB JSON document encoding
promotes buffers above 6 MiB to the same 32 MiB CAD file buffer, while
the ordinary non-JSON response limit is unchanged. Binary PCAD packing
promotes its IR stream and interned string table when either crosses
8 MiB. The 32 MiB file limit includes the header and chunk directory.

## Workspaces

- **Assembly** shows occurrences and mates with an icon-only toolbar
  (**Fastened mate**, **Revolute mate**, **Slider mate**, **Collision stop**,
  and **Fit view**) with hover tooltips explaining what each button does.
  Select an assembly in the Design tree and choose **Open assembly**. Drag a
  part directly from the Design tree onto an assembly row or into the open
  assembly viewport (where a live 3D preview follows the cursor and drops at
  that exact 3D position) — or press `I` (`P` cycles the part) — to place
  occurrences. Left-click and drag any ungrounded occurrence directly in the
  3D viewport to move it (if it is mated to other ungrounded occurrences, the
  whole connected mated group moves together in lockstep; release to commit as
  one Undo step, or press `Escape` while dragging to cancel). Click **Fastened**, **Revolute**, or
  **Slider** mate in the toolbar to open the floating **Mate** panel beside the
  Design tree: hovering any part shows a live 3D mate connector gizmo (ring,
  quadrant disc, RGB local X/Y/Z axes, and face corner/midpoint snap
  indicators), clicking picks connectors 1 and 2 into the panel's **Mate
  connectors** list with a live solved 3D preview, and the panel lets you
  switch mate type, remove/re-pick either connector, **Flip** the primary axis
  (`F`), **Rotate 90°** (`R`), **Solve**, **Ground** (`G`), or accept (`✓` /
  `Enter`) and cancel (`✕` / `Escape`). Pressing `M` or `J` opens quick
  keyboard mate mode for all 5 mate types including **Planar** and **Ball**
  (`V` re-solves). Scroll the mouse wheel in any 3D viewport to zoom smoothly
  toward the pointer down to close-up detail level. In orthographic mode,
  zoom changes the scale while the camera and pick rays stay in front of the
  framed geometry. This also applies to exploded views in the WebAssembly viewer.
  Both Part and Assembly 3D viewports use camera-relative three-point CAD
  studio lighting (key light with
  dual-lobe specular highlights, cool fill light, back rim light, Fresnel edge
  sheen, and hemisphere ambient) so planar faces, fillets, and curved surfaces
  stay clearly shaded from every orbit angle. Right-click any part or assembly
  occurrence in the Design tree — or right-click an occurrence directly in the
  3D assembly viewport (which opens the occurrence context menu with **Replace
  part**, **Disable/Enable collision**, **Rename**, **Properties**, **Mate**,
  **Fit view**, and **Clear selection**), click the material/color bar in the
  Design sidebar details panel, or right-click a solid face in Part view — and
  choose **Properties** to open the floating **Properties** panel: pick from 10
  physically shaded CAD materials (**Default**, **Aluminum**, **Steel**,
  **Brass**, **Copper**, **ABS Plastic**, **PLA Matte**, **Rubber**, **Wood**,
  **Acrylic**), 16 color swatches, or a custom `#RRGGBB` hex color with live 3D
  updates and full Undo/Redo. Occurrences inherit their source part's material
  and color by default and can override them individually (with **Reset to
  part** to clear an override). Click the **Collision
  stop** icon or press `K` to toggle live 3D collision prevention (enabled by
  default; stops dragged parts and 3D drop previews flush against other solids
  with smooth face sliding and a **Contact** indicator / amber highlight, or
  allows free overlap when turned off; you can also enable or disable collision
  per occurrence directly from its Design tree row icon or right-click menu),
  and click the **Fit view** icon (`Home`) to frame the assembly.
- **Part** shows the solid, visible default reference planes (**Top**, **Front**, **Right**) with a center Origin middle point, and its features with an icon-only toolbar (**New
  sketch**, **Edit sketch**, **Fillet / Chamfer edges**, **Loft**, **Feature
  history**, **Dimensions**, **− / + / Set value**, **Export STL**, **Export
  STEP**, **Fit view**, and **Objects**) and hover tooltips showing each
  action's name and shortcut. Each reference plane has a visibility eye icon in
  the Design tree (plus **Hide/Show plane** and **New sketch** on right-click)
  matching sketch visibility controls. Hovering any reference plane in the 3D
  viewport or Design tree highlights it with a golden-yellow tint and crisp thin
  yellow outline; clicking a plane in 3D selects it with a warm amber fill and
  circular steel-blue corner handles synchronized with the Design tree (drag any
  corner handle to resize the plane, with full Undo/Redo persistence), and
  clicking an already-selected 3D plane, face, edge, or vertex a second time
  unselects it. Select a part in the tree and choose **Open part**, or click the
  **Edit sketch** icon to open its current sketch.
- **Sketch** provides an icon-only drawing toolbar (**Select**, **Line**,
  **Rectangle** dropdown: Corner / Center / 3-point / 3-point center rectangle,
  **Circle** dropdown: Center / Diameter / 3-point circle / Ellipse, **Arc**
  dropdown: 3-point / Tangent arc, **Polygon / Slot** dropdown, **Spline**
  dropdown: Fit / Control / Periodic spline, **Point** dropdown: Point /
  Construction point, plus **Extrude**, **Profile**, **Dimensions**, **Solid**,
  **Patterns**, and **Dimension** (`D`)) with hover tooltips showing each active tool's name and
  shortcut; clicking any chevron (`⌄`) or right-clicking a split tool button
  opens its variant menu and remembers the chosen tool icon.
  The sketch origin (`(0, 0)`) renders with a center middle-point dot and
  participates in hover highlighting, snapping, and horizontal/vertical dashed
  alignment guides. Editing a sketch renders the evaluated solids and visible
  sketches strictly above it in the feature tree (in both normal-to-sketch and
  3D orbited sketch views) while dimming later features below it in the Design
  tree. **Right-drag** or use the **View Cube** directly inside
  Sketch mode to orbit and draw/snap in 3D while seeing the light-blue sketch
  plane frame and visible reference planes/solids above the active sketch; press
  **`N`** to return normal to the sketch plane.
  Press **`D`** (or click the **Dimension** icon) in Sketch mode to enter interactive **Dimension** mode: hover any side or curve (line, corner or rotated rectangle side, circle, arc, ellipse, polygon, or slot) to highlight it with witness lines and its current measurement, then click it to edit its driving dimension constraint directly inline on the dimension label (in millimetres or `#var` expressions; press **Enter** or click outside on the canvas to apply, click inside to place the cursor). Dimension mode stays active for consecutive side constraints; press **Escape** once to cancel an open inline value entry or again to return to **Select**.
  Overlapping shapes and cutting lines automatically subdivide into separate
  selectable profile regions (highlighted with a translucent fill and orange
  outline). Click **Select**, press `Escape` while using a sketch primitive
  tool, or press Shift+P to hover and left-click any cut, open curve/point,
  closed entity, or sketch vertex directly (clicking an already-selected
  item unselects it, and **Shift+Click** toggles items in a multi-selection);
  click the **Profile** icon (`P`) to cycle cuts, or right-click any
  selected cut, sketch item, vertex, or Design-tree geometry row for
  **Delete** (or **Delete N items**), **Extrude profile N**, or
  **Select profile N**. Pressing **`Delete`** on selected sketch item(s),
  a selected profile cut, or a selected sketch geometry row in the Design
  tree removes them along with any referencing sketch constraints and pushes
  an Undo step (`Ctrl+Z`). Drag with the **middle mouse
  button** to pan the sketch canvas (and use the scroll wheel to zoom or
  **Fit** / `Home` to re-center). Inside the 3D **Extrude** preview you can
  also click **Profile N** (`P`) to switch cuts live before applying.
  Right-clicking (without dragging) while drawing cancels the in-progress shape. Choose **Done
  sketch** or click the underlined **Part** breadcrumb to return to the owning
  part, even if the sketch has no solid. F12 switches between Part and Sketch.
  Extrude and Revolve create a feature and return to Part.

When you open a referenced part from an assembly, click the underlined
**Assembly** breadcrumb to return to that assembly from Part or Sketch.
The Assembly link stays available when you switch to another part used by
that assembly. Click any underlined ancestor to open that workspace, even
with the Design sidebar collapsed. The links stay available during feature
previews, sketch plane and face selection, and sketch tools. Navigating
cancels any unapplied preview or unsubmitted value and dismisses an open
Design context menu.
Undo and Redo restore the Assembly link from the original visit to a part.
In a narrow window the path can use the workspace names **Assembly**, **Part**, and
**Sketch** to fit. The toolbar uses paged controls when it needs more space
for the path.

From Part, click a planar face in the viewport to highlight that face and its boundary outline, then click **Sketch**, **New sketch**, or press Shift+S to start a new sketch directly on it. Hover or click any visible 3D edge (straight crease edges, curved/circular rims such as fillet end arcs or cylinder/hole rims, or visible sketch edges) to highlight it in orange with its measured length, then click **Edges** (or press H / Shift+H, or right-click directly on the edge) to chamfer or fillet straight or curved edges immediately. With no face selected, **Sketch** (F12) edits the active sketch and **New sketch** (Shift+S) asks for **Top (XY)**, **Front (XZ)**, **Right (YZ)**, or **On face** (then click a face). Keys 1, 2, and 3 select a plane while the chooser is open. Escape cancels.

To move an existing v4 sketch, right-click its Design row in Part and
choose **Sketch support**. Pick a reference plane or choose **On face**.
The face picker shows geometry from before the first feature that uses the
sketch. The edit keeps the sketch's local dimensions and feature references.
Undo restores the earlier support. If the change would lose a projected
edge, PuppyCAD keeps the original support.

Save writes all of the items and their sketches to the same PCAD file. The
**Save** icon lights up with an amber unsaved badge and underline whenever
there are unsaved changes, and dims once all changes are saved.
The curved arrows in the toolbar undo and redo edits. A dim arrow marks
an unavailable action. Ctrl+Z and Ctrl+Y are available from the keyboard.
Click **History** in Row 1 of the toolbar or press **Ctrl+H** to open the
resizable **History** sidebar (non-destructive branching timeline across both
3D and PCB edits). Each edit records an auto-labeled node with `You` / `Agent`
badges, live domain metrics, and relative timestamps; editing after jumping
back or undoing forks an amber sibling branch instead of discarding redo
history. Use **+ Checkpoint** or **\* Pin** to save persistent checkpoints
inside `.pcad` (`editHistory.checkpoints[]`, restored across reopen), filter by
**All**, **\* Checkpoints**, **PCB**, or **3D**, and click **Compare** to
view track/via deltas (`dTrk`, `dVia`) against any snapshot. Live/MCP callers
can also manage history via `create_checkpoint`, `restore_history`, and
`open_history` in `cad_apply` and inspect `editHistory` in `cad_status`.
The top-right **Close (`×`)** button closes the window; when unsaved edits exist,
clicking it once warns and a second click discards and closes.

The shared Flexscript CAD library evaluates the selected part or assembly.
The native editor draws the resulting
triangles through Flexscript's OpenGL renderer and uses its native font stack
for the toolbar.

## Design tree

The **Design** sidebar opens with the file, including a new empty sketch.
The default part appears as **Part 1** when its name comes from the filename.
Click a disclosure triangle to expand a part, sketch or group. Creating or switching to another part or assembly preserves the current expand/collapse state of already open items rather than collapsing them. Search by
name, type or ID to reveal matching records and their parents. Click a
part, assembly or sketch row to open its workspace and update the
breadcrumb. Other rows show their ID and available action. Selection sync works both ways: clicking a 3D feature face, edge, or vertex, visible Part-view sketch edge or vertex, reference plane, assembly occurrence, Studio part/instance, or 2D sketch item/region in the viewport highlights and scrolls to its matching row(s) in the **Design** sidebar (including multi-selected 2D sketch items, unfolding its owning container when collapsed); clearing the selection in the viewport clears the tree highlight. Conversely, selecting a Part feature (`Extrusion`, `Revolve`, `Loft`, `Fillet`, `Chamfer`, `Cut`, etc.), sketch/geometry row, reference plane, assembly occurrence/mate/connector, or Studio part/feature in the **Design** tree highlights it directly in the 3D viewport (in orange for features, 3D sketch curves, and occurrences).
Right-click a sketch to choose
**Edit sketch** or **Rename**, or right-click a part, assembly, folder, feature, occurrence, electrical design, PCB board, schematic sheet, net, or net class to **Rename** it or see its available actions. Design tree item renames edit the name directly in place inside the row (also triggered by double-clicking a renameable row's name, or pressing F2 when no numeric field is active; press Enter or click outside to apply, Escape to cancel). Right-click empty space below the rows in the **Design** sidebar to create a **New part**, create a **New assembly**, create a **New folder** (created inside the selected folder when a folder is selected, or at the top level otherwise, with **New top-level folder** offered when a folder is selected), create a **New netlist** (or open **Circuit** once an electrical design exists), or **Rename file** (for standalone Biscuit studio files, **Rename file** is offered). Right-click a folder to create a nested **New folder**, **New part**, or **New assembly**, collapse/expand it, or **Rename** it. Drag a part—or an **Electrical** / **PCB** / board row—directly onto an assembly row or into an open assembly viewport (with live 3D ghost preview) to insert an occurrence (automatically syncing the PCB to a linked 3D part when needed), or right-click **Electrical** / **PCB** / board rows and choose **Add to assembly** or **Sync to 3D part**; drag a part, assembly, or folder onto a folder row (or empty space below rows) to organize items into folders. Right-click a top-level part or assembly, press Ctrl+Shift+S, press Ctrl+N, or click the **Save** split-button dropdown arrow (or right-click **Save**) to choose **Save** (`Ctrl+S`), **Save as...** (saves a new copy while keeping the original file on disk), **Save as binary (.pcad)...**, **Save as JSON (.json)...**, **Save as text IR (.pcad.ir)...**, **Rename file...** (`Ctrl+Shift+S`) or **New project...** (`Ctrl+N`). Rename and Save as protect existing files.

Use `--ir INPUT OUTPUT.pcad.ir` to make a text copy and `--pack INPUT OUTPUT.pcad`
to build a binary container. `--unpack INPUT OUTPUT.json` writes compact JSON.
Use `--inspect FILE` to identify the format and `--dump FILE` to print the document.
Binary v1 containers include `META`, string-interned `IR01`, CRC-32 checksums and
an optional `MESH` display cache. See [the text format guide](pcad-ir.md) for a
Git workflow and details of what a conversion preserves.

Press Escape to dismiss the menu. With the tree focused, Up and Down
select rows, Left and Right navigate branches, and Enter opens the selected
action. Collapse the panel with **‹** or
F3 and reopen it with **Design ›** or F3. Drag the right border of the **Design**, **Objects**, or **Feature history** sidebar to resize it (press **Escape** during a drag to cancel, or double-click the border to reset to the default width); collapsing and reopening preserves the resized width.

In a v4 part, reference planes (**Top**, **Front**, **Right**) appear directly at the part level above sketches and features; expand a sketch to select its geometry or inspect its
constraints and dimensions. **Edit sketch** opens that sketch in its
owning part. Click the eye beside a sketch, or use **Show sketch** and
**Hide sketch** in its context menu, to control whether it appears in
Part mode. Unused sketches appear by default. Sketches used by an active
feature start hidden. Visibility changes support Undo and are saved in
the drawing. **Fit** includes visible sketches, even in a part with no solid.

Select a solid feature and choose **Feature history** to
inspect its rebuild state. **Open item** switches directly to another
part or assembly. In an assembly, selecting an occurrence highlights it.

In a standalone Biscuit file, expand **Parts**, **Features**, **Assembly**,
**Drawing sheets** or **Electrical** to inspect the saved design. Select
a sheet and choose **Open sheet**. The viewport shows the projected edges,
dimensions and callouts for the current model. Open another sheet from
the tree, or press **Escape** to return to the model. **Export PDF**
(Ctrl+P) writes the complete set beside the PCAD file. A repeated export
uses the next available name. The CLI also accepts
`--export INPUT.pcad OUTPUT.pdf`.

Right-click a standalone part and choose **Shell part** to hollow its
convex body. Select the open face in the part's local axes and set **Thickness**
in millimetres. **Evaluate** shows the proposed shell. **Apply** adds it to the
part's feature history as one undoable edit. Escape cancels the preview.
Right-click the shell feature and choose **Edit shell** to change the open
side or thickness. The shell rebuilds when its source changes.

Expand **Drawing sheets** and select **New sheet** to create a top view.
Open **Settings** (F2) on a sheet. Use Left and Right to choose a field
and Enter to edit it. You can change the sheet name, orientation, scale,
occurrence, edge visibility, and section depth. Set a scale denominator
of 0 for automatic fit, or clear the section depth to restore a projection.
On a detail sheet, you can change its name and magnification. Applied
settings update the preview and support Undo and Redo. Press Ctrl+S or
click **Save** to write them to the PCAD file.

## Finding a part in the drawing

Click **Objects** or press T in the solid viewport. Search for a body name, an
occurrence path or a driving field. Click an occurrence to highlight it and
inspect its full ID and world-space dimensions. Expand a subassembly to find
individual copies, or type a path such as `right/upper` to find one directly.
Selecting a driving field makes it the target of **Set value**, **+** and
**−**. For a v4 part, search for a feature by name or filter by
`depth`, `angle`, `width` or `height`. Rectangular profiles expose width and height
alongside their extrusion depth or revolve angle.

Press F2 or click **Set value** to edit the selected field. Lengths use
millimetres. Revolve and joint angles use degrees. Type a signed decimal with up to six fractional places.
Enter or **Apply** rebuilds the drawing and records one undo step. An invalid
value stays in the input for correction. Escape or **Cancel** discards the
pending entry. Text inputs support Left/Right/Home/End navigation, Ctrl+Left/Right
word jumps, Shift+Arrows/Home/End and click/double-click/triple-click/drag
selection, Ctrl+A to select all, Ctrl+C/X/V for clipboard copy/cut/paste, and
Ctrl+Backspace/Delete to erase a word.

In an assembly, choose a row under **Part definitions** to highlight its
placed copies. The inspector shows the occurrence name and full path.
Use the arrow buttons or Left and Right to choose a copy, then click
**Isolate** or press Enter. Double-click a definition with one placed copy
to isolate it immediately.

Double-click a visible occurrence, or select it in **Objects** and click
**Isolate**. The camera fits that occurrence. Picking, orbiting and hinge
dragging then use its surfaces. Click **Show all** or press F11 to restore
the assembly. Export includes every body in the active drawing or v4 item.
Isolation, search and camera commands stay out of the document history.

Click a labelled cube face for its standard view. **Views** lists all six
faces and isometric. The cube follows orbit and roll. Keys 1–6 select front,
right, top, back, left and bottom. Press 0 for isometric. In windows narrower
than 800 logical pixels, the arrows at the ends of the toolbar page through
the commands available for the current drawing.

## Biscuit standalone drawings

A `puppycorp.pcad` schema-version-1 file opens directly in orthographic view. Try
`tests/fixtures/sensor-unit.pcad`, copied from Biscuit's standalone
studio at `ea4670d`. Tab or **Next field** cycles through independent joint
values, literal parameters and editable feature dimensions. Use **+** and
**−** to change the selected value by one degree or millimetre, or F2 to
enter the value directly.

Click an occurrence to highlight it. Drag a hinged occurrence or its fastened
child to preview the angle. Release to accept it or press Escape to cancel.
Right-click a visible occurrence and choose **Fix** to pin its current world
transform. Shift+F10 or the Menu key opens the same menu for the selection.
Use Up, Down, Home or End to choose **Fix**, **Unfix** or **Fit view**.
Enter or Space applies the action. Escape or Tab dismisses the menu.
The toolbar and P also toggle the selected occurrence’s pin. **Unfix**
restores movement with its parent. Click the projection button or
press O to switch between orthographic and perspective views. Choosing a
standard view refits the standalone drawing after pan or zoom. Ctrl+S saves the
authored graph, including electrical and routing records. Ctrl+E exports
one STL per occurrence and Ctrl+Alt+E creates a named multi-object 3MF.
Click **STEP** or press Ctrl+Shift+E to export the current pose as a faceted
STEP assembly. Repeated occurrences refer to the same part definition.

The viewport uses the part colors stored in the drawing. In a routed
assembly, orange lines show individual wires, blue lines show shared
cable jackets and purple crosses mark positioned splices. Red identifies
routes with reported issues or unknown or interfering clearance. The routes
use the same camera and depth as the parts. A route attached to a moving
occurrence follows its hinge preview. Isolating one part hides the assembly
wiring. **Show all** restores it.

## Build and run

Install [Flexscript 0.3.0](https://github.com/J45k4/flexscript/blob/0.3.0/docs/upgrade.md#installing-030)
and put the installation's `bin` directory on PATH. Follow the
[checkout instructions](../README.md#build-and-run) to put the tested
Flexscript sources with the retained viewport and motor analysis APIs
under `./flexscript/`. Keep that checkout and its generated shaders together.
The 0.3.0 release bundle alone lacks these APIs.

```sh
flexscript --version
flexscript --print-sdk
test -f flexscript/libs/engine/viewport.flex
flexscript build
```

The [project manifest](../flexscript.json) pins the compiler version
and defines dependencies, outputs, assets, kernel sources and test suites.
Build products go to `workdir/flexscript/`. The manifest's
[SDK preparation hook](../tools/viewport-sdk.sh) pairs the installed compiler
with the local libraries and platform overlays in a private staging directory.
The WebAssembly target copies the browser adapters from the same checkout.

| Project command | Result |
| --- | --- |
| `flexscript build` | Native editor, ten kernels and the print checker |
| `flexscript build --target release` | Optimized editor with the same kernels and checker |
| `flexscript build --target wasm32` | Browser assets, WebAssembly editor and native server |
| `flexscript test -v` | Builds prerequisites and runs the selected suites with verbose output |
| `flexscript --print-sdk` | Prints the installed SDK directory before project preparation |
| `flexscript verify server/verified.flex --no-trusted` | Checks the server proofs without trusted assumptions |

Use `flexscript build --target server` or `flexscript build --target kernels`
to build those prerequisites individually. Flexscript stages compilation
outputs privately and publishes them after all requested targets succeed.

The SDK supports up to 4,096 globals and 262,144 calls, enough for the
full editor. The WebAssembly target sets `wasmMaxPages` to 32,767 and
uses the browser overlay with CPU fallback.

Put the matching compiler on `PATH`. The test runner passes it to
`run.sh` through `FLEX_COMPILER`. Edits in the local Flexscript checkout
apply on the next project build without a system-wide installation.

```sh
flexscript build
cp tests/fixtures/extruded-rectangle.pcad workdir/flexscript/block.pcad
workdir/flexscript/puppycad workdir/flexscript/block.pcad
```

To start a part, launch the editor with an unused project path, for example
`workdir/flexscript/puppycad workdir/flexscript/new-part.pcad`. The new
part starts with an empty XY sketch. Choose **Rectangle** and click opposite
corners. To add a hole, choose **Circle** and click its centre and rim inside
the rectangle. Click **Extrude** or press X to open a 3D preview.
The default is a 10 mm blind extrusion. **Depth** (D) accepts a value
in millimetres. **End** (E) cycles Blind and Symmetric, with Through all
and Up to body available for cuts and joins. **Flip** (F) reverses
Blind or Up to body. **Operation** (O) cycles New body, Cut and Join
when an earlier body is available. For Up to body, click **Target** (U)
then click the earlier solid, or use Tab to cycle eligible bodies.
Apply (Enter) commits one undo step. Cancel (Escape) returns to the
sketch. Right-drag orbits the preview, middle-drag pans, and Home fits it.

Choose **Line** to draw a segment by clicking its two endpoints. Lines that
meet end to end can enclose a profile, including one with a concave outline.
In the sketch canvas, R, C and L select rectangle, circle and line. E
commits a quick 10 mm extrusion, P cycles closed
regions, and Tab selects another sketch in the part. The wheel changes the
sketch scale. Escape cancels an unfinished shape. Undo and redo work across
sketch creation and extrusion. The project file is created on its first save.

Press **F8** or choose **Dimensions** to edit a sketch made of lines, circles
and points. **Next sketch** cycles through the supported sketches in the part.
Click a line to select it, or use **Next line** (Tab). Its length and the
sketch's degrees of freedom appear above the viewport. **Set length** (F2)
edits the driving dimension while holding the start point. Joined curves
follow the edited line when the remaining constraints allow it. **DOF <=**
marks an upper bound in sketches with smooth joins. Drag either endpoint
to preview the motion permitted by the sketch constraints. The opposite
endpoint stays in place. Escape cancels a drag, and releasing the pointer
accepts it as one undo step. **Done** returns to the previous view. Ctrl+S
saves the drawing.

In **Dimensions**, choose **Relations** and select **Parallel** or
**Perpendicular**. Click the line to keep first, then click the follower.
The relation works with existing lengths, fixed points and coincident
endpoints. The follower stays selected for **Set length** (F2). Select the
same pair and direction again to remove the relation.

Choose **Equal** in the same control to link the lengths of two straight
lines. Pick the line to keep first and the follower second. Once linked,
a driving dimension on either line changes both lengths. A conflicting
fixed point or another driving length can prevent the edit.

Choose **Concentric** to link the centers of two circles, ellipses or their
arcs. Click the curve to keep first, then the follower. A driving distance
or permitted drag on either center moves both. Each curve keeps its own
size and orientation.

Choose **Tangent** for two circles or circular arcs that touch externally.
It also works between a straight line and a circle, ellipse, circular arc or
elliptic arc. Pick the source first, then the follower. Contact may fall on
the extension of the straight line. An arc must include the contact point
within its sweep. For **Internal tangent**, pick the outer circular curve
first and the inner curve second. A driving dimension rebuilds the contact
while keeping the relation.

Choose **Normal** (N) in **Dimensions → Relations**, then click a line,
circle, ellipse, arc, or fit or control spline. Click the endpoint of a
different line. That endpoint stays on the source and the line stays
perpendicular when dimensions or spline points change. Contact stays
within the source segment, sweep, or spline. At a spline join, the adjacent
spans must share a nonzero tangent.

Choose **Midpoint** in **Relations**, click the source line or arc, then click
a point, line endpoint or supported shape center. Changing a source dimension
moves the follower. On an arc, the midpoint lies halfway through the signed
sweep. Pick the same source and follower again to remove the relation.

Choose **Point on curve** in **Relations**, then click a straight line,
circle, ellipse, arc or spline and the follower anchor. The anchor can slide
along the curve and stops at the nearest endpoint of an open curve. At a
spline crossing, the drag follows the branch nearest the cursor. Changing a
driving dimension or dragging a source spline handle updates the contact.

Open **Patterns** (F5) in a sketch. Click source geometry to select it,
then choose **Grid** (G) or **Circular** (C). Click a member to select an
existing pattern, or press P to cycle through patterns. Tab selects the
next field and F2 edits it. Grid fields cover columns, rows and both step
vectors in millimetres. Enter `2 x 3` in **Columns** or **Rows** to change
both counts in one edit. This can preserve an attached face when the total
number of pattern instances stays the same. Circular fields cover count,
angle and center.
Choose **Pick center** (R) and click a sketch anchor to follow it, or click
an empty position for a fixed center. Drag a blue grid handle to change its
spacing vector. Shift keeps the original direction. Drag the circular sweep
handle to change the angle, or hold Shift to snap to 15°. Dragging the center
moves its referenced sketch anchor. Escape during a drag cancels the preview.
Releasing accepts it as one undo step.

Choose **More tools → Offset** (F4) in a sketch, then click a source outline
and enter a signed distance. One line selects its connected chain up to
the next fork. Positive distances expand closed chains, circles, rectangles,
polygons and slots. For an open line, the positive side is to its left when
traversed from its start to its end. Click an existing copy with the same
tool to change its offset. In **Dimensions**, **New offset** (F4) uses the
selected line, circle or circular arc. Each creation is one undo step.

In a sketch with saved offsets, choose **Offsets** (O) in **Dimensions**.
The affected copies are highlighted together. Press **F2** to enter the
signed distance, or press **O** again to select the next offset. A line
chain keeps its mitered corners when the distance changes. An edit that
would collapse an edge or circle leaves the drawing at its previous size.

In **Dimensions**, choose **Mirror** (M), click a straight line as the axis,
then click the point, line, circle or circular arc to copy. The new geometry
stays linked. Dragging either member moves its counterpart across the line.
A dimension on either mirrored circle or arc drives both radii. Editing
an arc's sweep updates its counterpart by the same angle in the opposite
direction. Turning the axis reflects the arc's starting direction.

To reflect two existing anchors, choose **Mirror**, then **Pair anchors**
(P). Pick the axis, the anchor to keep, and its counterpart. Repeat the
same pair and axis to remove the relation. Escape cancels an unfinished
pick. Undo restores the geometry and its relation in one step.

Click a circle's rim to select its diameter. Tab switches between fields,
including the radius. The highlighted guide spans the diameter or runs
from the center to the rim. Press F2 to enter a length or a formula such
as `#bore + 6 mm`. **Set reference** (R) makes the selected field a
measurement. A driving diameter updates a reference radius when the sketch
variable changes. Delete removes the selected annotation. Circle centers
can also anchor distances or be dragged subject to their constraints.

For an ellipse, open **Dimensions** (F8) and click the rim to select
**Width**. Tab cycles through **Height** and **Rotation**. Both lengths
measure the full axis. Rotation uses degrees counterclockwise from sketch X.
F2 accepts a value or expression such as `2 * #span` or `-0.5 rad`.
On an elliptic arc, clicking the curve selects sweep first, followed by
the same three fields. **Set reference** releases the selected driver and
displays the measured value. **Set driving** fixes its current value.

Click a circular arc to select its radius. Tab selects its signed sweep.
Click an elliptic arc to select its sweep directly. F2 accepts an angle in
degrees or radians, including expressions such as `-2 * #turn`. The two
guide lines connect the center to the start and end of the selected sweep.
Reversing a semicircle from 180° to −180° keeps its chord and puts the
solid on the opposite side. An edit that opens an extruded profile reports
the failure and retains the previous solid.

Saved TypeScript v4 elliptic arcs keep their IDs and original sketch-arc
records when edited. A chord or other connected edge can close the arc
for extrusion. A construction arc stays out of the solid.

To drive a line with a formula, choose **Variables** (F3) and enter
`w = 1 in`. Apply it, select the line, and enter `#w + 6.725 mm` in
**Set length**. The line measures 32.125 mm. F2 reopens the saved formula.
Changing `w` to `2 cm` rebuilds the line at 26.725 mm and updates connected
geometry in one undo step. In the variable editor, Tab cycles through
definitions and a blank entry for creating another variable. Renaming a
variable updates its references. Clear an existing definition to delete it.
A variable used by another definition or dimension must remain defined.

To place a point, choose **More tools** and then **Point** or **Datum**.
Click once per point. Period selects Point and Shift+Period selects Datum.
A filled square marks an ordinary point. A hollow square marks a construction
point. Both can anchor a dimension. A point adds no edge to a solid profile.

Press **W** or choose **More tools → Conics → Construction**. Click one
or more sketch entities. Click a selected entity again to deselect it.
**Apply** (Enter) converts the selection to construction geometry. If
every selected entity is already construction, Apply restores it to
ordinary geometry. **Escape** cancels the selection. Blue dashed curves
remain available as sketch guides and do not contribute to extrusion
profiles. Undo restores the entire selection in one step.

In the F8 sketch editor, drag a point marker to preview its motion. Driving
dimensions can move connected geometry or limit the point to an axis or
circle. A fixed point stays in place. Release to accept the move as one undo
step, or press Escape while dragging to cancel it.

Press **N** to add a distance. Pick two line
endpoints, circle centers or point markers in the viewport, including construction points.
The pick order sets the sign of an X or Y distance. During picking, **X**
and **Y** select an axis, **D** measures straight-line distance, **R**
switches between driving and reference, and Escape cancels.

Press **D** outside picking to cycle through existing distances. **F2** edits
a driving value or formula. **R** converts the selected dimension between
driving and reference. A reference dimension follows the geometry and leaves
the sketch free to move. **Delete** removes the selected dimension. Edits,
conversions and deletions can be undone.

These tools support up to 32 anchors per sketch. A line contributes two
endpoints and a point primitive contributes one. The solver also handles
horizontal, vertical, driving length, fixed endpoint and coincidence records.
For example, opening the Rust `graph-constrained-line.pcad` fixture and
setting its length to 125.125 mm leaves the start at (−50, 20) and the end
at (75.125, 20). The line retains two degrees of freedom for translation.
A drag that holds the opposite endpoint therefore leaves this line in place.

To revolve the selected profile, choose **Revolve** or press **8**. Pick a
sketch line, pick two points, or choose **X axis** or **Y axis**. The profile
may touch the axis along an edge and must stay on one side of it.

The preview starts at 360 degrees. Type the sweep or choose **Angle** (A)
to edit it. Use **Flip axis** (F) to reverse the sweep. When an earlier solid
is available, **Operation** (O) cycles through **New body**, **Cut** and
**Join**. **Apply** (Enter) adds one feature, and **Cancel** (Escape) returns
to the sketch. Select a saved revolve and press F2 to edit its angle.

Choose **Loft** or press **9** to connect two closed profiles on different
sketches. The picker highlights the current profile. Use **Next sketch**
(Tab) and **Next profile** (P), then **Use profile** (Enter) to choose the
first section. Choose the second section and click **Create loft** for a
separate body or **Join loft** to add it to the active body. Enter and
Shift+Enter perform those actions. Escape returns to the previous view.
Both sections must have a single outer loop. If the surface would cross
itself, the picker stays open so you can choose another section.
The picker creates two-section lofts. When opening or exporting a saved
project, the CAD library also supports additional sections, matching
holes across sections and lofts that cut material from a body.

Choose **Edges** or press **H** to chamfer a solid. Choose **Fillet** or
press **Shift+H** for a round. Click each visible straight or curved sharp edge
(including fillet end arcs, cylinder rims, circular hole rims, and circular boss
base junctions) to include it, or select an edge directly in Part mode first. Selected edges turn amber,
and clicking one again removes it. Click **Radius** / **Distance** (or press
**D** / **F2**) to change the default 1 mm size and inspect the live 3D bevel
or round preview before choosing **Apply** or pressing Enter. Press F2 on the
created feature’s dimension later to edit it. Escape cancels
the selection. The saved file records the edges and the dimension so you
can reopen the drawing and edit the finish.

For a saved TypeScript chamfer, select its feature in the Design tree.
Press F2 to edit `d1`, or press Tab to select `d2` first. **Objects** lists
both fields under **Driving fields**. Enter millimetres. Entering zero for
`d2` makes it follow `d1`. The feature keeps its original extrusion-edge
reference. Supported selectors include a single corner or rotated rectangle,
regular polygon, circle, ellipse, capsule or one closed loop of straight
sketch lines extruded blind from a reference plane. On a concave loop,
the saved selector must identify an eligible convex edge.
With primitive or straight-line apertures, the saved selector can identify
an outer edge or an aperture rim.
A plate with a directly authored corner rectangle and a sampled curved
aperture supports saved outer-edge chamfers.
For face-attached blind joined extrusions, the parent face must resolve to
the same host face in both editors. Saved fixtures cover top caps, mirrored
bottom caps and aligned sides, including the inside wall of a through hole.

Open **History** or press **F7** to inspect a v4 part’s solid features.
Click a row or use Left and Right to select it. **Suppress** (S) toggles
a feature. **Delete feature** or Delete removes the selected feature and
keeps its source sketch. PuppyCAD blocks deletion when a downstream feature
or sketch depends on it. **Roll before** (B) and **Roll after** (A) set where
evaluation stops. **Restore end** (E) evaluates the entire timeline again. Up and Down
move the selected feature earlier or later. The editor rejects moves that
break a dependency or change a boolean’s target body. Ctrl+Z and Ctrl+Y
undo and redo these edits. Ctrl+S saves the timeline to the open file.
Escape closes the panel.

A failed feature shows its reason in the toolbar when selected. The viewport
can still display independent bodies. Repair or suppress the failed feature
before exporting. Rolling back before the first feature leaves an empty
viewport. Reopen History to move the rollback position forward.

To edit a supported TypeScript PartBuilder file, select a solid step in
Design and open **Feature history**. Tab cycles through the available
dimensions and translations. **Set value** (F2) edits the selected value.
The operation and extent buttons change the Boolean or choose between
blind and through-all extrusion. For a circular loft, edit the radii,
height or segment count. For its shell, edit the wall thickness. For a saved
profile finish, edit the chamfer distance, fillet radius or fillet segment
count. For a saved solid edge finish, edit the chamfer's two setbacks
or the fillet's radius and segment count. For an extrusion with multiple
filled regions, Tab also reaches the extra regions' dimensions and positions.
Each region uses the same extrusion direction, depth and operation. Up and
Down move a step one slot. Each accepted edit keeps the document's original
sketch and solid-step records and can be undone.

Click a PartBuilder sketch in Design to edit it. **Dimensions** (F8)
opens the saved dimensions and relations for supported lines, circles,
full ellipses, circular arcs, elliptic arcs, regular polygons, and points.
Expand the sketch and select a polygon or capsule to reach **Set sides**
or **Set width**. You can also point at its outline in Sketch and press F2.
An existing capsule width expression opens in the width editor. Use
**Dimensions** (F8) to inspect the width, update sketch variables, or switch
between a driving and measured width. Choose **Smooth** (J), click the slot
outline, and drag a free cap center. With one driving center distance, the
opposite cap follows as needed to keep that distance. If the opposite cap
is fixed, drag along the set radius around it.
The saved center distance also appears in the **Dimensions** distance list.
Select it and press F2 to enter a value or expression such as
`#stock * 3 + 2 mm`. The edit moves both free cap centers, or resizes the
capsule from a fixed cap, and can be undone. Press R to switch the distance
between driving and measured. The distance cannot be edited while other
driving geometry couples both caps.
The same tool exposes the points of control and fit splines, including closed
fit splines. The sketch toolbar adds lines, circles,
rectangles and points, including in files without a solid. The editor saves
the original records and sketch IDs. Editing an arc or spline rebuilds the
outline in its original order. **Patterns** (F5) creates or edits grid and
circular patterns in the same file, retaining the IDs of surviving copies.
An edit that would redirect a referenced profile, extrusion face or numbered
edge finish is rejected before it enters Undo history.

For Biscuit standalone schema-1 files, open **History** (F7), or right-click
a feature or part in Design and choose **Feature history**. In a narrow
window, **History** is on the last toolbar page. Select a modifier
and use **Suppress** or **Restore** (S) to preview the change. **Move earlier**
and **Move later** (Up and Down) preview an adjacent reorder. Press **Apply**
(Enter) to add the edit to Undo history, or **Cancel** (Escape) to return to
the applied feature state. Dependency errors leave the authored order in place.
Open History from a part to preview an earlier feature on that part’s main
body (A). Earlier previews close with Escape and never change the part’s output
feature. Saving and exporting during a preview use the applied document.

If a standalone part’s final modifier fails and its previous body and
suppression both evaluate to closed solids, the file opens directly in History
with the failed feature selected. Preview the earlier body or stage suppression,
then press **Apply** to repair the file. Saving and exporting stay unavailable
until a repair is applied. Unsupported records still open in the source reader.

The **Profiles** toolbar provides these placement modes.

| Tool | Picks |
| --- | --- |
| **Diameter circle** (Shift+D) | Two opposite points on the rim |
| **Center rectangle** (Shift+R) | The center and a corner |
| **3-point rectangle** (T) | Two points on the first edge, then a point setting the height |
| **3-point centered** (Shift+T) | The center, a side midpoint, then a point setting the perpendicular half-height |
| **Polygon** (Shift+G) | A center and a vertex |
| **Slot** (Shift+S) | Both cap centers and a point on the side wall |

Open **Dimensions** (F8) to drive the rectangle’s width, height or
rotation. All three rectangle modes save an editable rectangle with its
center and axes. The diameter circle uses the ordinary circle dimensions.

A polygon starts with six sides. Point at its outline and press F2, or
select it in the Design tree and choose **Set sides**, to change the count
to 3–64. **Dimensions** drives its radius and rotation. Press F2 over a slot or choose
**Set width** in the tree to change the full width in millimetres while
keeping both cap centers in place.

Choose **More tools → Conics → Ellipse** (Shift+E). Click the center, the
endpoint of the first axis, then a point to set the perpendicular height.
For a **3-point circle** (Shift+C), click three points on the rim. The third
click commits the shape. Backspace retracts the last pending point. A
collinear third point leaves the first two picks available for correction.

Choose **More tools → Conics → Split** (Shift+X). Click two distinct points
on an ellipse’s rim, or click once inside an elliptic arc or spline. A split
opens a periodic spline at the chosen point. Each split is one undo step.
After saving and reopening, editing the width, height or rotation of an
elliptic piece in **Dimensions** (F8) still updates the whole ellipse.

Choose **More tools → Edit → Trim** (Q), then click the interval you want to
remove from a line, circle, ellipse, arc or spline. Retained spline pieces
use editable control points. Trim and Split keep existing Normal and Point
on curve relations on the piece that contains their contact. Trim removes
the relation when its contact is cut away and keeps the follower geometry.
**Extend** (Shift+Q) lengthens the end of a line
or a circular or elliptic arc nearest your click to the first boundary it
reaches. Arc intersections respect the saved sweep. Projected boundaries
continue to follow their source. Each edit can be undone.

In **More tools**, choose **Tangent** (Shift+J) and pick an endpoint on a
line, finite circular or elliptic arc, or open spline. Then click the new
arc’s endpoint. **Smooth**
(J) joins the nearest endpoints of two curves. Select the curve to keep in
place first, then the curve to align. Selecting the same pair again removes
their smooth join. To reshape a joined chain, select a curve with **Smooth**
and drag one of its handles. Release to apply one undo step. Escape cancels
the drag. Select a closed spline with **Smooth** to edit its points.
Changing a driving arc radius, axis length, rotation or sweep carries its
joined curve. The editor rejects an edit if it conflicts with another driver
or requires deforming a closed smooth chain.

Choose **More tools** for arcs and splines. For a three-point arc (A), click
the start, a point on the arc and the end. A fit spline (S) passes through
the points you pick. A control spline (B) takes four points for its first
cubic segment and three more for each additional segment. A periodic fit
spline (K) closes smoothly through at least three points. Choose **Finish**
or press Enter to accept a spline. Backspace removes the last pending point
and Escape discards the pending curve. Each accepted curve is one undo step.
Home fits the sketch and its supporting face guides in the window.

To sketch on a solid, choose **Face sketch** or press F, then click the
visible face. The sketch opens with the supporting face outline and any
holes shown as guides. Draw in its local coordinates. Save and reopen to
continue drawing, or press V to inspect the solid and V again to return.
**Extrude** joins the new material by default. Click **join** or press O to
cycle through join, cut and new body. A face cut runs inward. Escape
cancels a pending face pick.

In a face sketch, **Use edges** in Conics or Shift+U projects the supporting
face boundary as lines, circles and arcs. Other curved contours retain
their straight segments. **Pick edge** or U lets you click a straight body
edge guide, and Escape leaves the picking tool. The blue projected geometry
follows its source and can form a profile. The **Line** tool snaps to a
projected line within six pixels. A line across a closed straight outline
splits it into separate profiles. Click **Profile** or press P to cycle
through them. The amber
outline shows the region used by the next extrusion. **Construction**
turns selected geometry into guides and excludes it from the profile.

| Control | Action |
| --- | --- |
| Click the dimension label or press Tab | Cycle through the selected extrusion’s editable dimensions, then select the next extrusion. All supported profiles expose depth. Corner rectangles also expose width and height. |
| Click + or − | Change the selected dimension by 1 mm. The keyboard also accepts keypad + and −. |
| **Extrusion options** in the Design tree or F4 in Part mode | Reopen the extrusion preview to edit its operation, depth, direction or end condition. |
| Sketch / Solid or V | Switch between the selected profile’s outer and inner outlines and the shaded solid. |
| Left-click a solid | Select and highlight the clicked sharp corner vertex, straight or curved 3D edge (including circular rims and visible Part-view sketch edges, with measured length), planar face, or smooth curved surface (such as a cylinder wall or fillet, with its boundary outline) on the nearest body or occurrence, and highlight and scroll to its matching feature, sketch entity, reference plane, or occurrence row in the **Design** tree. Click empty space or click the selected item again to clear the selection and tree highlight. Hovering over a visible 3D vertex, edge, face, or curved surface (or a sketch vertex, edge, or outline midpoint in 2D) highlights it live — edge midpoints show a yellow square marker, and moving horizontally or vertically from hovered reference points shows yellow dashed alignment guides and snaps while drawing. |
| Right-click a selection | Open a context menu with available actions for a selected 3D vertex (**Center view here**, **Copy coordinates**, **New sketch...**, **Mate**, **Fix/Unfix**, **Fit view**, **Clear selection**), 3D edge (**Fillet edge**, **Chamfer edge**, **Copy length**), 3D face (**New sketch on face**, **Normal to face**, **Section view** / **Add section cut** / **Replace section**, **Flip section**, **Exit section view**), 2D sketch item/region (**Delete** / **Delete N items**, **Extrude profile N**, **Select profile N**, **Dimensions & constraints**, **Fit view**), or 2D sketch vertex (**Line from vertex**, **Circle at vertex**, **Rectangle from vertex**, **Dimensions & constraints**, **Center view here**, **Copy coordinates**, **Delete**). Right-clicking directly on an unselected 3D vertex, 3D edge, or 2D sketch item selects it and opens its context menu. |
| Middle-drag | Pan the 3D view. The grabbed point follows the pointer. Pan, orbit and cursor zoom share the same ±5 m camera offset range per axis. |
| **Views** below the view cube | Choose a standard orientation or an inspection view stored on the current assembly. An inspection view places the camera in perspective without editing the model. |
| Right-drag | Orbit freely in 3D without a Z-up lock. The surface point where the drag begins stays at its original screen position, even when working near the end of a large assembly. A tangential drag at the viewport rim rolls the camera. |
| Arrow keys, mouse wheel | Orbit and zoom the solid view. |
| Fit or Home | Recenter the drawing and restore the opening zoom at the current orientation. |
| Undo / Redo | Move through the edit history. Ctrl+Z and Ctrl+Y also work. |
| Save or Ctrl+S | Save to the open `.pcad` file. External content changes prevent overwriting the file. |
| Rename file (Ctrl+Shift+S or right-click **Save**) | Rename and save the open `.pcad` file to a new filename without overwriting existing files. |
| Export or Ctrl+E | Write a binary STL per body beside the project, choosing unused filenames. |
| Slice or Ctrl+Shift+P | Open the [slicer simulation](slicer.md) on the current solid, selected assembly part or whole assembly. |
| S in the slicer | Toggle simulated supports off or everywhere. Choose **Bed only** in the panel for supports starting on the build plate. |
| Ctrl+Alt+E | Write all bodies in the selected part to one 3MF beside the project, choosing an unused filename. |
| STEP or Ctrl+Shift+E | Write a faceted AP214 `.step` file beside the drawing. A repeated export uses the next unused filename. |

An assembly can supply up to ten inspection views in `data.cameraViews`.
Each entry has a short `name`, an `eyeMm` position and a distinct
`targetMm` point in the assembly frame. Both vectors are XYZ triples in
millimetres, within ±5,000 mm per coordinate. The editor skips malformed
entries. Selecting a view restores its eye position even if moving parts
changed the overall bounds. The optional [OpenCar design](../README.md#local-designs)
offers **Cockpit**, **Driver** and **Outside** in the same menu.

```json
{
  "cameraViews": [
    {"name": "Cockpit", "eyeMm": [-337, 0, 1237], "targetMm": [650, 0, 782]}
  ]
}
```

The shared library evaluates corner and rotated rectangles, circles,
ellipses, regular polygons, capsules and connected arc, elliptic arc, line
and spline segments on XY, XZ and YZ reference planes
and on the cap or side faces of earlier extrusions. Editing a supporting
extrusion rebuilds its face sketches. A cut on a face runs inward by default.
It uses the saved segment counts and profile IDs, including holes, islands
and disconnected regions. The evaluator rejects touching or intersecting
contours outside projected subdivisions.
Extrusions support blind, symmetric, through-all or up-to-body extents and
cut/join operations. The evaluator respects feature order,
suppression and rollback. Width and height edits preserve the rectangle centre
or the fixed corner. Unsupported sketch dependencies produce an edit error.
General sketch solving, additional solid features and edge and vertex picks
for assembly mates are tracked in the [migration plan](flexscript-migration.md).

## View mode

Open an assembly and click **View mode** or press **F5**. To start
directly in the viewer with the [local OpenCar files](../README.md#local-designs), run

```sh
./run.sh --view-mode designs/opencar/OpenCar-EV1.pcad.ir
```

Editing tools disappear. Drag on the background to orbit, middle-drag to
pan and scroll to zoom. The view cube and **Views** menu remain available.
In OpenCar, choose **Switches** to look down at the driver's door. Hover
over a rocker or handle to see which mechanism it operates. If the toolbar
is narrow, use the arrows to step through the controls. At the smallest
widths, click the displayed control name to cycle to the next one.

| Action | Result |
| --- | --- |
| Tap a modeled control | Travel to the opposite stop. Tap again in motion to stop. |
| Hold for at least 320 ms | Move until release or the travel limit. The next tap reverses direction. |
| Select a toolbar control | Show its current displacement or angle and both direction buttons. |
| **Stop** or **Space** | Stop the active control. Starting another control leaves the first in place. |
| **Reset** or **R** | Restore all positions as they were on entry, including unsaved edits. |
| **Home** | Return to the assembly's home view, or fit the assembly. |
| **Exit view**, **Esc** or **F5** | Discard the preview and restore the editor camera. |

Motion uses the assembly solver in a private preview. Fastened parts
follow their parent, so opening a door carries its glass, and the window
can still travel on the rotated door. Travel time is illustrative. The
preview does not model motor current, torque, contact stops or pinch
protection. It sends no commands to physical devices. Use the mechanical
checks and product requirements separately for clearance and collision
assessment.

### Authoring controls

An assembly without controls still supports camera navigation. By default
each powered prismatic mate uses its `electricDrive.controlId` as its
switch. An explicit `data.viewControls` array replaces these defaults.
The following excerpt from the OpenCar assembly binds a passenger window
to both its local switch and the driver's switch bank.

```json
{
  "viewHome": "Outside",
  "controlView": "Switches",
  "viewControls": [
    {
      "name": "Front right window",
      "shortName": "FR window",
      "mateId": "mate-128",
      "travelMs": 2400,
      "inputs": [
        {"id": "inst-1752"},
        {
          "id": "inst-1724",
          "signalPath": ["inst-578", "inst-580", "inst-729", "inst-594", "inst-592"]
        }
      ]
    }
  ]
}
```

- Optional `viewHome` and `controlView` name entries in `cameraViews`.
  The first sets the opening camera and the second adds a shortcut.
  A camera can specify an occurrence ID in `anchorId`. Selecting it in
  View mode applies that occurrence's current motion to the saved eye and
  target. The camera stays still during travel so the motion is visible.
- Each control needs a name, a unique mate ID, and at least one installed
  input occurrence. Use `shortName` for narrow toolbars. Set `travelMs`
  to the full stroke time from 100 to 60,000 ms. The default is 2,200 ms.
- A powered slide uses the same motor, switch, harness and supply checks
  as `drive_mate`. The button is its controller or a part directly fastened
  to it. A remote button's `signalPath` starts with its own controller, follows
  installed BOM connections and ends with the target loom and controller.
- A revolute mate needs a servo. Assign handle occurrences in `inputs` and
  label the low and high stops with `minLabel` and `maxLabel`. For example,
  a left door with limits `[-65, 0]` uses `"Open"` and `"Close"`.
  Either joint type is limited to the intersection of its mechanical
  limits and its actuator command range.
- The live bridge rejects edits during preview. `--live status` includes
  `viewMode.controls`, `running`, the selected mate and `moved` occurrence
  origins in millimetres. Inspect, query, measurement and requirements
  operate on the original design. A screenshot captures the displayed pose.

## Live AI Agent Bridge & MCP Server

The [solid tools guide](solid-tools.md) covers the `solid_tool` operations
available to `cad_apply` and `--project … apply`, their units, and how to
reference earlier bodies. Blind extrusions also accept a signed
`startOffset` in millimetres.

Every running PuppyCAD GUI opens a local owner-only (`0600`) Unix domain socket at `/tmp/puppycad-live-<pid>.sock` (and publishes `/tmp/puppycad-active.json`, overridable via `PUPPYCAD_LIVE_SOCK` / `PUPPYCAD_LIVE_REGISTRY`) so an AI coding agent (Claude Code, Codex, Antigravity) or script running side-by-side can inspect and edit the open design in real time. Every agent batch commits as a single `Ctrl+Z` Undo step and redraws the 3D viewport immediately. Auto-discovery connects directly to the active Unix socket (so it works across PID namespaces/sandboxes), and `screenshot` renders off the back buffer without waiting on compositor swaps while auto-downsampling HiDPI framebuffers (`<= 1600×1200`).

### Offline `--project` & Live CLI commands

Use `puppycad --project FILE <subcommand>` to inspect, query, edit, simulate, export, or render a `.pcad`, `.pcad.ir` or `.json` file directly on disk without a running GUI or server (with `render` / `screenshot` running headlessly on `libEGL.so.1` — no `DISPLAY` or `Xvfb` needed):

```bash
puppycad --project model.pcad status
puppycad --project model.pcad slice --printer generic --all-layers
puppycad --project model.pcad slice --part Base --supports --bed-only --all-layers
puppycad --project model.pcad slice --part Base --printer k1-max --supports --check-creality
puppycad --project model.pcad query --bom --pcb
puppycad --project model.pcad query --bom-usage --assembly Vehicle
puppycad --validate-requirements product.requirements.json
puppycad --project model.pcad check-requirements product.requirements.json
puppycad --project model.pcad apply '[{"op":"set_appearance","target":"Base","material":"aluminum"}]'
puppycad --project model.pcad render preview.png --yaw 35 --pitch 22 --zoom 95 --width 1280 --height 800
```

```bash
puppycad --live status                                  # Open file, mode, active item, camera, selection
puppycad --live inspect                                 # Full live document JSON (or RPC {"cmd":"inspect","summary":true})
puppycad --live query                                   # Live 3D bounding boxes, sizes, materials/colors
puppycad --live measure A B                             # Box and mesh clearance for a pair
puppycad --live measure --mesh                          # Assembly mesh overlap scan
puppycad --live measure --animation NAME --samples 9    # Clip timeline with intervening collisions
puppycad --live camera '{"yaw":35,"pitch":25,"zoom":120}'
puppycad --live apply '[{"op":"set_appearance","target":"Base","material":"aluminum"}]'
puppycad --live set-doc updated.json                    # Replace full live document as one Undo step
puppycad --live screenshot preview.png iso              # Native OpenGL PNG capture of live 3D view
puppycad --live undo | redo | save | view iso|top|front|right|fit
```

Supported `apply` operations:
- **Items**: `create_part`, `create_assembly`, `open_item`, `delete_item`, `rename`
- **Sketches**: `add_sketch` (on plane or face), `add_rectangle`, `add_circle` (with optional `segments`), `add_line`, `add_polygon`, `add_arc`, `add_spline`, `add_ellipse`, `add_slot`, `add_regular_polygon`, `add_point`, `toggle_construction`, `set_dimension`
- **3D Features & History**: `extrude` (with `endCondition`, `flip`, `targetId`), `revolve`, `loft`, `fillet`, `chamfer`, `edge_finish`, `suppress_feature`, `delete_feature`, `rollback`
- **Assemblies & Mates**: `insert_occurrence` (with `scale`, `color`, `material`), `move_occurrence`, `remove_occurrence`, `replace_occurrence_part`, `ground_occurrence`, `add_mate`, `remove_mate`, `drive_mate`, `solve_assembly`, `add_coupling` (`gear` ratio or `four_bar` closed-loop linkage), `remove_coupling`
- **Motion & Animation**: `set_mate_limits`, `create_animation`, `delete_animation`, `set_keyframe`, `open_motion` (plus `cad_measure` with `animation`/`samples`/`mesh` for collision sweep)
- **Mechanical Rules Check (MRC)**: `set_mech_rules`, `add_mount_interface`, `remove_mount_interface`, `add_mech_connection`, `remove_mech_connection`, `auto_route_cables`, `open_mrc` (plus `cad_query` with `include_mrc`/`sweep_joints`/`animation`/`samples` and `--project FILE route-cables [SPEC_JSON_OR_FILE] [--save]`)
- **Appearance, Scene & History**: `set_collision`, `set_appearance`, `set_plane_visibility`, `set_camera`, `view`, `undo`, `redo`, `save`

### Motion Timeline, Animations & Rigid-Body Physics

A prismatic mate with an `electricDrive` holds its commanded displacement
along the parent connector's local Z as the parent moves. The build applies
this solver extension to the staged CAD library. Use `drive_mate` with
`control` and an absolute `distanceMm`, or record a `distanceMm` keyframe.
The [electric slide guide](product-requirements.md#electric-slides) covers
mate creation, travel limits, the switch and motor bindings, and the BOM
links that establish a path to the supply.

When you drag a hinged door, the preview carries the powered glass and
its attached parts at their current offset. The editor reuses the loaded
mesh and groups adjacent parts with the same motion into one draw call.
Releasing the mouse commits the solved assembly as one undoable edit.
Press Escape during a drag to discard the preview. A passive slider still
requires the constraint solver. Selecting a grounded component stops
the translation search as soon as the editor finds its anchor.

Assemblies can store named keyframe animation clips (`animations`), optional mate joint limits (`limits: [min, max]`), and mechanical joint couplings (`couplings`: `gear` ratio/offset or `four_bar` closed-loop linkage) directly in `.pcad`, `.pcad.ir` and `.json` files, surfaced in the Design tree under **Animations** and via the **Motion** toolbar dock (timeline scrubber, Play/Pause/Loop playback, `+ Clip`, `+ Key` snapshot, `Limits:ON`, and `Collide:ON` full-clip clearance/collision sweep). Driving any master/input (or back-driving a slave/output) mate via mouse drag, toolbar `+/-`, `drive_mate`, or single-track animation automatically solves all coupled joints in real time.

For a gear coupling, the driven angle equals the input angle multiplied by
`ratio` plus `offsetDeg`. Both values accept finite JSON numbers with
magnitude at most 5,000. The solver preserves fractional coefficients during
forward and reverse driving, then rounds the resulting angle to a millionth
of a degree. Omitted values default to 1 and 0 respectively. Invalid supplied
values reject the edit. The optional [OpenCar bearing study](../README.md#local-designs)
uses fractional ratios for its two cages and the spin of each ball.

For [vehicle dynamics](vehicle-dynamics.md), choose **Suspension** in View mode
or press **S**. The EV-1, rolling chassis, front strut and rear spring have
physics clips with a `vehicle` object. These integrate a coupled four-wheel
model using the assembly's `vehicleDynamics` profile. The Motion dock, offline
`--simulate`, `--render`, multi-pane HUD and `analyze vehicle` use the same
state and articulated assembly poses. In the rolling chassis, choose
**Short hump**, **FL** and **Next hit** to inspect contact between the
stabilizer and wishbone. Choose **All** to return to the whole chassis.
**Split grip** keeps the road heading fixed and plots four brake lock
traces above the wheel readouts. To check moving parts use the
`clearancePairs` study option. The ordinary keyframe sweep cannot infer
these poses from mate keyframes.

The [electric steering studies](vehicle-dynamics.md#electric-power-steering)
compare assisted and manual operation, loss of power and a free wheel
driven by hand torque. In **Drive**, **E** opens the motor circuit until
reset. A capture HUD can read numeric channels such as `eps.driverTorqueNm`
and `eps.busW` alongside corner loads and steering angles.

Other clips with `"mode": "physics"` (or `--physics` passed to `--render` / `--live record`, and headless `puppycad --simulate INPUT.pcad [--animation NAME] [--duration MS]`) compile the assembly into Flexscript's general 3D rigid-body physics engine (`libs/physics/api.flex`): `fasten` groups become compound rigid bodies with volume/density inertia, revolute rotors become exact analytic cylinders, `revolute`/`prismatic`/`cylindrical`/`planar`/`ball` mates become 6-DOF joints with velocity motors (`velocityDegPerSec`/`velocityRadPerSec`/`rpm`) or PD servos, and `gear` couplings become physical 1-DOF ratio couplers. Setting `"freeBase": true` releases the world-pinned base onto the floor (`floorZ`, gravity `-9.81 m/s²`, Coulomb tire/ground friction) so motors and steering drive the mechanism physically. Interactive **Motion** dock playback (`Play` and timeline scrubbing) streams rigid-body transforms directly to the GPU vertex buffer at up to 60 FPS for both kinematic and `"mode": "physics"` clips without rebuilding part CSG each frame.

### MCP Server (`puppycad --mcp`)

The native Flexscript stdio MCP server connects to the live GUI with `puppycad --mcp [--socket PATH]`. Use `cad_status`, `cad_inspect`, `cad_query`, `cad_check_requirements`, `cad_measure`, `cad_apply`, `cad_set_doc`, `cad_screenshot`, `cad_record`, and `cad_export`. Server mode also supports `cad_catalog_list` and `cad_catalog_open`.

Add `--requirements FILE` to pin [product acceptance rules](product-requirements.md) for the session. Call `cad_check_requirements` to read the pinned rules and check the current assembly. Each successful `cad_apply` and `cad_set_doc` includes a fresh `requirements` report. The design has met the rules only when `requirements.passed` is true. Without a pinned file, pass the rules object to `cad_check_requirements` explicitly.

```json
{
  "command": "/path/to/puppycad/workdir/flexscript/puppycad",
  "args": ["--mcp"]
}
```

The local Python 3 bridge in `mcp/puppycad_mcp.py` also supports `--requirements FILE`. It uses the native executable to validate the file at startup.

## File operations and tests

Open a `.step` or `.stp` file in PuppyCAD to make a new single-file PCAD
drawing from one of its faceted solids. **Previous** and **Next** select
a body by its STEP name and entity number. Right-drag to orbit the preview
and scroll to zoom. **Import** accepts the body in one undo step. Ctrl+S
saves beside the STEP file, choosing an unused filename.

For a file with assembly placements, choose **Assembly** or press A to
preview the whole assembly in a new drawing. **Import** accepts it as one
undoable edit. The drawing keeps reusable part and subassembly definitions,
their occurrence names and the rigid placements stored in the file.
**Previous** and **Next** return to individual body selection. Whole-assembly
import is also available for an empty standalone design or Biscuit's original
starter drawing.

In an existing standalone PCAD drawing, click **Import STEP** or press
Ctrl+I. Enter the STEP path. Relative paths start in the drawing's folder.
**Target** cycles between adding a part and replacing an existing imported
shape. Replacement preserves its node ID, part references and assembly
placements. Escape cancels and returns to the previous camera view.
Each imported shape records its source filename, entity number, body name
and the SHA-256 of the file it came from.

Use `--step-bodies` to list valid body IDs for a headless import. A STEP
file containing one solid can be imported without specifying its ID.

```sh
workdir/flexscript/puppycad --step-bodies sensor.step
workdir/flexscript/puppycad --import-step sensor.step support.pcad --body 5897
workdir/flexscript/puppycad --import-step sensor.step sensor.pcad --assembly
workdir/flexscript/puppycad --roundtrip input.pcad output.pcad
workdir/flexscript/puppycad --export input.pcad output.stl
workdir/flexscript/puppycad --export input.pcad output.3mf
workdir/flexscript/puppycad --export input.pcad assembly.step --assembly "Arm assembly"
flexscript test -v
```

Opening a recognized drawing with an unsupported record shows **Read-only**
and identifies the record. The check includes other parts in the file,
suppressed features and features below the rollback bar. A v4 solid preview
can show the earlier geometry. A sketch with unsupported constraints can
show its saved curves in local sketch coordinates. **File source** displays
the original JSON.
Tab switches between source and preview when both are available. In the
source view, use the wheel, arrows, Page Up, Page Down, Home or End. In the
preview, the arrows rotate and the wheel zooms. Escape or the top-right **Close (`×`)** button closes the file.
A newer schema opens directly to source. Removing an unsupported record in
a capable editor allows PuppyCAD to reassess the drawing on its next open.
When the source inspector identifies an unsupported record or schema,
`--roundtrip` copies the original bytes, including spacing and line endings.

Round-trip serializes the project graph and preserves unknown JSON fields.
Export evaluates the selected part or assembly in the file. For a part,
STL uses numbered filenames for additional bodies. For an assembly, STL
uses the instance names and 3MF stores one named object per instance. For a v4 file, use
`--export input.pcad output.3mf --assembly NAME` to select an assembly by
name or ID for that export.

STEP accepts `.step` and `.stp`. The writer retains v4 part and solid names,
assembly occurrence names and poses, and standalone nested subassembly
definitions. Scaled or reflected v4 occurrences get distinct local geometry.
The writer requires closed oriented shells and limits the file to 2 MiB.
It reports enclosed void shells as unsupported. A failed export preserves
the previous file.

Drag a servo-driven occurrence with the left mouse button to move its hinge.
The picked point follows a circle around the solved world axis and stops at
the servo limits. A fastened child can also serve as the handle. Release
to accept one edit, or press Escape before releasing to restore the pose.
A rigid subtree previews with a GPU transform. Other supported mechanisms
use the shared solver to evaluate their preview.

In a v4 assembly, click **Mate** and pick a vertex, edge or face on each of
two different instances. A visible corner has priority near the pointer,
followed by an edge, then the face underneath. You can pick just outside
a silhouette. **Isolate** restricts picking to the visible occurrence.

The two markers show where the connectors will meet. A straight edge
supplies its midpoint and direction. A curved edge highlights the entire
run and marks its center. Picking a circular hole or shaft rim places the
connector on its axis. A face supplies the surface point you clicked.
The second face points inward, and an edge axis can reverse to agree with
the other connector. Choose **Fasten**, **Revolute**, **Slider**, **Planar**
or **Ball** with the toolbar or keys 1–5. Before choosing the second
element, keys 1–6 switch views and right-drag orbits. Escape cancels.

For the keyboard shortcut, select the first element, hover over an element
on another instance and press J. To fasten an instance at its current world pose, select
it and press G, or press J over empty viewport space. Each accepted mate is
one undoable edit. Ctrl+S saves its connectors, mate and solved placements.

To move an individual instance, open **Objects**, select the occurrence
and click **Placement**. Click an X, Y or Z value to enter a translation
in millimetres, an XYZ Euler rotation in degrees or a scale factor. A
negative scale reflects the part along that local axis. Free copies of the same part
keep their placements. Enter applies the edit and solves the assembly.
If a mate holds the occurrence, the panel shows its resulting placement.
Ctrl+Z and Ctrl+Y undo and redo each accepted edit. **Back** returns to the
occurrence details.

To switch an occurrence's part definition, select it directly under its
assembly in the Design tree and choose **Replace part**. Click a part in the chooser,
or use **Search parts** to filter the list. The occurrence retains its ID,
placement, connectors and mates. Use **Cancel** or Escape to close the
chooser. An invalid replacement leaves the existing assembly intact. Right-click
any occurrence row (or click its right-side collision icon) to choose
**Disable collision** / **Enable collision** for that individual occurrence;
the preference supports Undo/Redo and is saved in the `.pcad` file.

To move or rotate a connector frame in a v4 assembly, expand **Connectors**
in the Design tree and select the connector. Click an X, Y or Z value below
the tree and enter its position in millimetres or rotation in degrees.
Attached frames use the occurrence's local coordinates. Ground connectors
use world coordinates. Enter solves the linked mates and records one undo
step. If the mates conflict, the editor keeps the previous assembly pose.

Use **Rename ID** to change the connector's saved ID and update its mate
references. **Attach to** opens a list of eligible occurrences and **World**.
The entered position and rotation carry over to the destination coordinate
system. The editor rejects an attachment that puts both ends of a mate on
the same occurrence.

To inspect a connection, open **Objects**, select an occurrence, and choose
a row under **Mates**. The row names the mating partner. The inspector shows
the mate type, ID and both connector IDs. For a revolute mate, click **Set
angle** or its current angle to enter degrees. Entering 0° also creates a
servo on an undriven revolute mate.

With a mate selected, **Remove mate** or Delete detaches it, removes its
drivers and releases endpoint connectors that no other mate uses. The freed
part keeps its displayed pose. With an occurrence selected, **Remove
instance** or Delete removes that occurrence and its attached mates. Other
copies still reference their original part definition. Each removal supports
undo and redo. An assembly saved with its last occurrence removed reopens
ready for **Insert**.

A selected assembly opens in its solved pose. Tab selects a servo. Click
**+** or **−** to adjust its home angle by one degree. Save records the angle
and the mated instances' world transforms. Fastened, revolute, prismatic
(slider), planar and ball mates are supported. The solver keeps the first
instance's rigid group and any world-fastened groups grounded. **Solve**
records the computed placements as one undoable edit. Save writes them back
to the open file. A set of conflicting mates produces an evaluation error.

## Regression tests

Run `flexscript test` from the repository root on x86-64 Linux. Flexscript
compiles the selected SDK's `flextest` runner and builds the web application
and server when the selected tests use them.
The runner supplies a filtered suite plan to the driver. `--list` only
performs discovery, so it skips the editor, kernels and browser build.
Shared assembly, geometry and serialization tests live in Flexscript.
PuppyCAD exercises those features through its editor, exports and live API.

```sh
flexscript test --list
flexscript test tests/project*.flex -v
flexscript test tests/window --filter extrusion -v
flexscript test tests/pcb*.flex tests/esp32_servo_stress.flex -v
flexscript test --filter requirements --json
```

With no path argument, `flexscript test` searches only PuppyCAD's `tests/`
directory, including when you pass `--list`, `-v` or `--filter`. The
Flexscript checkout has its own test suites. Pass an explicit path to
select a different directory or individual files.
The runner discovers zero-argument `fn test_*()` functions in `tests/`.
Use `-v` for individual results and skips. The final runner summary counts
files. The timeout defaults to 360,000 ms per file and can be overridden
with `--timeout`. Use `--keep-temp` when debugging a crash.

The model tests exercise the public CAD library and the native executable.
They check round trips, rejected edits, failed writes, and STL and 3MF
topology, bounds and volume. Install `unzip` and libxml2 for 3MF inspection,
and `/usr/bin/ffmpeg` for the turntable GIF check.
The geometry cases in `tests/fixtures/geometry/` start with a drawing and
apply successive `set` and `remove` operations to its fields and array
indices. Each case records the expected edit, report, solid measurements
or rejection.

The window and live-editor suites need Xvfb, xauth, libX11, libXtst, SDL2,
Mesa EGL/OpenGL with llvmpipe, Fontconfig, FreeType, HarfBuzz and libpng.
See the [CI workflow](../.github/workflows/ci.yml) for the Ubuntu packages.
The harness starts a private authenticated Xvfb display, clears Wayland
connections, and uses software rendering with two llvmpipe threads. It finds
Xvfb on PATH or at `workdir/flexscript/headless/Xvfb`. Tests use temporary
drawings and sockets and save screenshots under `workdir/flexscript/`.
MCP parity tests launch both the native server and the existing Python 3
compatibility bridge. The tests and their assertions run in Flexscript.

The browser tests use the Chromium DevTools protocol with SwiftShader.
Install Chromium or Google Chrome, or set `CHROME_BIN` to an executable.
If neither browser is found the browser tests are skipped. CI requires a
browser. The FlexDB tests use a private loopback server and temporary
database and run independently of Chromium.

### Optional integration data

The airflow test runs a short simulation using automatic backend selection.
On CPU it checks the grid limits. On RDNA it also checks a 180-step run
and the binary slice header. Set `PUPPYCAD_TEST_GPU=1` to require RDNA for
this case and the [geometry regressions](hybrid-compute.md).

The OpenCar tests use `OpenCar-EV1.pcad.ir`, `Bearing-Motion.pcad.ir` and the
requirement files in [`designs/opencar/`](../README.md#local-designs).
They skip when that directory is absent. If the directory exists or you set
`PUPPYCAD_OPENCAR_DIR`, missing files fail the tests. To use a separate
checkout without a symlink, run

```sh
PUPPYCAD_OPENCAR_DIR=../designs/opencar flexscript test -v
```

STEP validation and hardware tests are opt-in.

```sh
PUPPYCAD_TEST_OCCT=1 flexscript test tests/project*.flex -v
PUPPYCAD_TEST_HARDWARE=1 flexscript test tests/hardware -v
```

The STEP cross-check uses Open CASCADE's `DRAWEXE` on PATH to validate solids
and measure exported volumes and bounds. `PUPPYCAD_TEST_FREECAD` is accepted
as an alias for the same check.

Hardware tests use temporary copies of local PuppyBot designs. They are
skipped by default. When enabled, a missing input or a failed mechanical
check fails the test. Set `PUPPYCAD_HARDWARE_DIR` to change the input root
from `workdir/`. The full hardware suite reads these paths under that root.

- `puppybot.pcad`
- `puppybot-designs/cm5-native/puppybot-cm5-native.pcad`
- `puppybot-designs/cm5-stack/puppybot-cm5.pcad` and `cm5-stack.pcad` in the same folder
- `puppybot-designs/cm5-stack/PuppyBot.pretty/` with the `USB_C_Receptacle_HRO_TYPE-C-31-M-12_Edge.kicad_mod` and `ESP32-S3-WROOM-1_Edge.kicad_mod` footprints

## Netlist & Electrical Rules Check (ERC)

PuppyCAD natively supports a first-class electrical netlist stored under top-level
`project.electrical` in both native v4 `.pcad` (text IR, JSON and binary containers) and
Studio/Biscuit schema-v1 documents:

- **`net_classes`**: Design rule classes (`id`, `name`, `minimum_width` mm, `clearance` mm).
- **`components`**: Logical/physical parts (`id`, `reference`, `value`, `footprint`, optional `part_id` link to a 3D part/occurrence, and `pins` with `id`, `number`, `name`, `role`, and optional `no_connect`).
- **`nets`**: Connectivity nets (`id`, `name`, optional `class_id`, and `endpoints` of `{component_id, pin_id}`).

### Desktop UI & Inspection

- **Design tree**: Creating a netlist from the Design tree right-click menu (**New netlist**) or clicking **Circuit** creates `project.electrical` immediately and reveals **Electrical** (alongside **Circuit** and **PCB**) in the tree. Whenever `project.electrical` exists, the **Electrical** group lists **Circuit**, **PCB**, **Net classes**, **Components** (`REF (Value)`), **Nets**, **Boards**, **Schematics**, and **Harness**. Selecting **Electrical**, **Circuit**, **PCB**, a net, a component, a net class, a schematic sheet, or a PCB board opens the corresponding full-viewport electronics workspace in place of the 3D viewer; selecting any mechanical Part, Assembly, Sketch, or Mate switches back to 3D.
- **Unified Circuit & Netlist workspace (`Circuit` toolbar button / Design tree)**: Combines the interactive schematic canvas (`src/schematic.flex`) and the collapsible **Nets / Comps / ERC** inspector (`src/netlist.flex`) in a single shared component—toggled with the **Inspector** header button (`+Net`, **+R / +C / +LED / +IC / +Hdr**, **PCB**, **Back to 3D** / `Escape`). Selecting a net, component, or ERC issue in the inspector highlights the matching symbol, pins, power flags, and wires live on the schematic canvas (and selecting a symbol on the canvas syncs the inspector).

### Authoring, ERC, DRC & Export APIs

- **Live bridge / MCP (`cad_apply`)**:
  - `add_net_class`, `remove_net_class`
  - `add_component`, `remove_component`
  - `add_net` (supports `{component, pin}` objects or `"REF.PIN"` shorthand strings), `remove_net`
  - `connect_pin`, `disconnect_pin`, `set_pin_no_connect`
  - `open_netlist` (`tab`: `"nets"` | `"components"` | `"erc"`, `select`: ID/name/reference — opens the unified Circuit workspace with the inspector docked)
  - `generate_schematic` (auto-generate `electrical.sheets` schematic layout from `electrical.components` and `electrical.nets`), `place_symbol`, `wire_pins`, `open_schematic` (optional `inspector` boolean)
  - `generate_pcb` (`board`, `name`, `width`, `height`, `thickness`, `clearance`, `autoRoute`), `set_board_outline`, `place_footprint`, `add_track`, `remove_track`, `add_via`, `add_mounting_hole`, `add_copper_zone`, `add_pcb_text` (`text`, `layer`: `"F.SilkS"` | `"B.SilkS"`, `at` / `x`/`y`, `size`, `thickness`, `rotation`, `align`: `"center"` | `"left"` | `"right"`), `update_pcb_text` (`id`, optional fields), `remove_pcb_text` (`id`), `place_ref_label` (`component`, optional `at`/`ref_at`, `rotation`/`ref_rot`, `size`/`ref_size`, `hide`/`hide_ref`, `locked`/`ref_locked`, or `reset: true`), `solve_silkscreen` (optional `bake: true`, `lock: true`), `auto_place_pcb` (`board`, optional `seed`, `seeds` — constraint-driven multi-seed PCB auto-placer in `src/pcb-placer.flex` enforcing board-outline, courtyard, mounting-hole, keepout, and edge-connector rules while minimizing signal HPWL, ratsnest crossings, decoupling distance, and coarse congestion), `auto_route_pcb` (`board`, optional `preserveExisting`, `seed` — integer starting seed where `0` is deterministic baseline, `seeds` — number of multi-start seeds to evaluate and keep the best-scoring result), `start_autoroute_race` (`board`, optional `baseSeed`, `seeds`, `cols`, `rows`, `preserveExisting`, `paused`, `hideSidebar`, `optimizePlacement`), `step_autoroute_race` (optional `steps`, `finish`), `apply_autoroute_race` (optional `index`, defaults to best-scoring winner, optional `keepOpen` to preview candidates in 3D without closing the race), `cancel_autoroute_race` (while active, `cad_status` exposes `autorouteRace` progress and per-seed placement/routing metrics), `sync_pcb_to_3d` (`board`, `name`, `assembly`, `translation`, `rotation`, `open`), `open_pcb` (`view`: `"2d"` | `"3d"`, `preset`: `"iso"` | `"top"` | `"bottom"`, optional `visibleLayers`: `"all"` | `"F.Cu"` | `"B.Cu"` | `["F.Cu", "B.Cu", "Vias", "Zones", "F.Silk", "B.Silk", "Board", "Ratsnest"]`, `showLayers`, `focusComponent` / `focusNet`), `focus_pcb_item` (`component` | `net` — highlight and frame in whichever 2D PCB, 3D PCB, or synced 3D Part/Assembly viewer is active)
- **Live query (`cad_query`)**:
  - `include_netlist=true` returns the full `netlist` and live `erc` report checking for duplicate IDs/references/names, missing net classes, dangling endpoints, multi-net pins, `no_connect` violations, output/power driver conflicts (`error`), and empty nets, single-pin nets, unconnected pins, or undriven `power_in` rails (`warning`).
  - `include_pcb=true` (with optional `board`) returns `electrical.boards` and live `drc` report checking copper-to-copper clearance, board-edge clearance, net class minimum track width, drill overlap/edge clearance, out-of-bounds pads, and unrouted net connections.
- **Exports (`--export` / `cad_export`)**: Supports `.net` (KiCad version E S-expression netlist), `.net.json` (JSON netlist + ERC report), and `.kicad_pcb` (KiCad 8 S-expression PCB with `Edge.Cuts`, `F.Cu`/`B.Cu` footprints & pads, `segment` tracks, `via`s, `zone`s, `F.SilkS`/`B.SilkS` `gr_text` markings, and mounting holes).

### Circuit / Schematic Editor

In a project with several schematic sheets, expand **Electrical → Schematics** and select a sheet to edit it. Each sheet has its own symbol positions and wires. The sheets share component identities and nets. **Wire** and `wire_pins` add only missing endpoints to the chosen sheet. On a single sheet, wiring still brings in all missing components. **Auto-Layout** rebuilds the selected sheet from the entire netlist.

Under **Electrical → Circuit** (or **Schematics**) in the Design tree—or via the top **Circuit** pill and the **Circuit** button inside the PCB editor—PuppyCAD opens the unified pan/zoom 2D schematic canvas backed by `project.electrical.sheets` (with a live preview layout from `electrical.components`/`nets` before a sheet is saved):

- **Auto-generation (`Auto-Layout` / `generate_schematic`)**: Classifies parts into power/connector, IC, and passive/load columns, infers IEEE symbols (`resistor`, `capacitor`, `diode`, `led`, `inductor`, `voltage`, `connector`, `ic`) from designators, converts power rails (`VCC`, `5V`, `GND`, etc.) into clean supply/ground rail flags, and routes orthogonal signal wires across `electrical.nets`.
- **Interactive editing & multiselect**: **Select** (`S` / `1`), drag a marquee box on empty canvas (hold **Shift** to add to selection), **`Shift+Click`** to toggle symbols, or **`Ctrl+A`** to select all symbols on the sheet. Drag any selected symbol (also directly from the **Wire** tool when not mid-wire) to move the entire selection together snapped to the 20-unit grid, nudge all selected symbols with **Arrow keys**, press **`R`** to rotate 90°, **`Delete`/`Backspace`** to remove selected symbols from the sheet, switch to **Wire (`W`)** to connect pins directly onto nets, toggle **No-Connect (`X`)**, quick-add **+R / +C / +LED / +IC / +Hdr**, pan with right/middle drag, zoom with the mouse wheel, and press **`Escape`** to clear selection / return to **Select** (or close to 3D).

### Printed Circuit Board (PCB) Editor

Under **Electrical → PCB** (or **Boards**) in the Design tree—or via the **PCB** button inside the Circuit workspace—PuppyCAD opens a full-viewport 2-layer interactive PCB layout canvas backed by `project.electrical.boards` (compatible with both native v4 projects and Biscuit Studio files such as `tests/fixtures/sensor-unit.pcad`):

- **Footprint library & Capacity Mesh Autorouter (`Auto-Route` / `generate_pcb` / `auto_route_pcb`)**: Places footprints (`0603`, `0603_LED`, `0805`, `1206`, `SOT-223`, `SOT-23-6`, `SOIC-8`, `TQFP-32`, `DIP-8`, `ESP32-WROOM`, `USB_C`, `JST_PH_2`/`JST_PH_3`, `PinHeader_1x02`/`1x03`/`1x04`/`2x02`, SDK THT/SMD footprints, and parametric multi-pin fallback) inside a millimeter board outline with M3 mounting holes, stitches copper-zone nets across all 2 or 4 layers (`F.Cu`, `In1.Cu`, `In2.Cu`, `B.Cu`) with local BFS escape-to-zone and Stage 4c rip-up-and-reroute fallbacks, and runs a multi-stage Capacity Mesh & Hypergraph autorouter pipeline (`src/pcb-autorouter.flex`): adaptive quadtree space subdivision into `CapacityMeshNode` regions, boundary port edge graph, hypergraph A* with negotiated congestion & selective rip-up, topological crossing unraveling & uniform port distribution, guided + weighted 4-layer 0°/45°/90° A* with 2-hop angled fine-pitch escape fanouts, compact fine-pitch escape vias (`0.35/0.15 mm`), SMD pad-entry neck-down (`0.15 mm` validated by DRC), detailed rip-up-and-reroute with Steiner T-junctions, octilinear trace simplification & redundant via elimination, exact rectangular-pad obstacle avoidance, optional `preserveExisting` fixed-route preservation, automatic multi-seed fallback when `seed: 0, seeds: 1` leaves unrouted connections or exceeds the differential-pair skew limit (plus explicit `seed` / `seeds` multi-start scoring), and an interactive **`Race`** configurable `cols × rows` side-by-side live race view (`src/pcb.flex` / `src/pcb-autorouter.flex`, defaulting to `4×4` = 16 seeds with live `2x2` / `3x2` / `4x4` / `8x8` / `12x12` layout buttons, or any `seeds` / `cols` / `rows` up to `16×16 = 256` via MCP). On native Linux, both multi-seed `auto_route_pcb` (automatic fallback stops once a fully connected route meets the differential-pair skew limit) and live `Race` views (`paused: false`) run in parallel across CPU cores via `fork()` + `MAP_SHARED` shared-memory tiles, falling back automatically to single-threaded stepping in WASM web builds. Seeds run live through Capacity Mesh → Congestion → Routing → Polishing, highlight the best winner, and can be clicked to apply (`Finish Now`, `Apply Best`, `New Seeds`, `Cancel` / `Esc` / `Enter`).
- A board with `copperLayerCount` set to 4 exports `In1.Cu` and `In2.Cu` alongside the two outer layers. Track and zone layer names are preserved in the KiCad file. The default stack has two copper layers. Set `assemblyShowRouting` to false to hide traces, vias and copper fills in assembly views while keeping solder lands and packages visible. The PCB editor retains the routing.
- An optional board `stackup` lists the physical copper and dielectric layers from front to back. Each row has a positive `thickness` in millimetres. Dielectric rows also give a `type` of `core` or `prepreg`. Optional `material` and `epsilonR` fields carry the material name and relative permittivity. Two-layer boards use three rows and four-layer boards use seven. Set `impedanceControlled` to true to export KiCad's dielectric constraint flag with this stack.
- Board holes are unplated mechanical cuts (NPTH). The 3D preview keeps these cuts open when you hide vias, including on imported perimeters with more than 24 points. Use an explicit plated pad for a conductive mounting connection.
- The PCB canvas and 3D preview follow the saved board perimeter and copper polygons, including stepped edges and concave notches. **Sync 3D** uses a single closed perimeter with 3–24 vertices on the 0.001 mm grid. Its bounds must match the declared board size. Rectangles stay editable as rectangles. Other perimeters become sketch lines, with mounting holes inside the outline. Check edge clearance against the actual polygon before fabrication. The preview does not certify clearance or recalculate the fill.
- A copper zone can set a positive integer `priority` to take precedence over a lower-priority fill on the same layer when KiCad refills the board. The default priority is zero.
- A component may provide a `landPattern` for its named `footprint`. Set `min` and `max` to the package bounds and list the copper `pads` in placement `pad_pins` order. Each pad has a string `number`, `at` and `size` XY pairs in millimetres, a `shape` of `rect`, `circle` or `oval`, and an optional round `drill` diameter. Repeated pad numbers can share a pin, as for exposed-pad arrays.
- The Hirose `DF40HC(3.0)-100DS-0.4V` footprint has two rows of 50 surface-mount lands on a 0.4 mm pitch and a recessed 3D housing. To inspect a board stack, open its mechanical assembly. Each linked PCB uses its own occurrence transform, so the assembly can show the carrier and daughterboard together.
- **Interactive editing, cross-selection & navigation**: Selecting a component or net in **Design → Electrical** highlights it and frames the camera directly onto it when the 2D PCB viewer, 3D PCB viewer, synced 3D Part/Assembly viewport, or Circuit schematic is active (right-click **Show on PCB** jumps straight to the PCB layout; clicking an unrelated 3D Part row opens the Circuit inspector). Clicking a footprint, track, or 3D component package in the 2D PCB, 3D PCB, or synced 3D Part/Assembly viewport selects and highlights the component/net in place and unfolds/scrolls to its matching row in the Design tree. Scroll the mouse wheel in the 2D PCB editor for cursor-anchored zoom up to `5000%` with an adaptive fine dot grid down to `0.1 mm`, and drag a marquee box on empty 2D PCB canvas (hold **Shift** to add), **`Shift+Click`** footprints to toggle selection, or press **`Ctrl+A`** to select all footprints; drag or **Arrow**-nudge selected footprints together snapped to `0.5 mm`, press **`R`** to rotate 90°, **`F`** to flip front/back (`F.Cu`/`B.Cu`), **`L`** to toggle active copper layer (or click **Layers** in the header to solo `All` / `F.Cu` / `B.Cu`, switch `[Use]` routing layer, or toggle `F.Cu Copper`, `B.Cu Copper`, `Vias & Drills`, `Zones`, `F.Silk`, `B.Silk`, `FR-4 Board`, and `Ratsnest & DRC`), `**T`** to route tracks interactively (or press **`V`** mid-route to drop a via and switch layers), **`V`** to place standalone vias, **`X`** (or **Text**) to place custom silkscreen markings (`board.texts` on `F.SilkS`/`B.SilkS` — click to select/drag, **`R`** rotate, **`F`** flip front/back, **`Enter`/`F2`** edit text, **`Delete`** remove), **`Delete`** to remove a selected track, and **`Escape`** to clear selection / cancel route / return to **Select**. Live cyan **ratsnest airwires** track unrouted pad pairs and red rings highlight real-time **DRC** violations in the status bar.
- **3D PCB View (`3D` button / key `3`)**: Renders inside PuppyCAD's unified 3D viewport (shared camera, **View Cube**, and **Views** dropdown) showing the drilled green FR-4 substrate with gold-collared mounting holes, raised `F.Cu`/`B.Cu` copper traces, pads, vias, copper zones, crisp vector-stroke `F.SilkS`/`B.SilkS` silkscreen markings & component reference designators, and 3D component packages (`ESP32-WROOM` RF shield + gold PCB antenna, `USB_C` metallic shell + recessed tongue, `JST_PH` shrouded connectors, `0603`/`0805`/`1206` passives, `SOT-223`, `SOT-23-6`, `TQFP`/`SOIC`/`DIP` ICs with pins, domed `LED`s, and `PinHeader` shrouds/pins), with a shared **Layers** selector (**Layers** button or **`L`** key) to inspect individual layers or hide the FR-4 board and silkscreen for X-ray copper/via inspection. Hovering any component package or copper trace/via/pad in the 2D PCB, 3D PCB, or synced 3D Part/Assembly viewport highlights the hovered component (outline/wireframe box + surface highlight) or net live, and clicking selects and syncs the component or net with the **Electrical** tree. Left-drag or right-drag to orbit freely (with edge rim-roll and surface-pivot orbiting), middle-drag for 1:1 cursor-anchored pan, scroll to zoom smoothly toward the cursor down to close-up component detail, press **`O`** (or click the **Persp / Ortho** footer pill) to toggle Orthographic vs Perspective, press **`Home`** / **Fit** to re-center, use **`0`–`6`**, **Arrow keys**, **Top** / **Bottom** / **Iso**, or the **View Cube** to orient views, and inspect or drive the camera via `--live` / MCP (`cad_status`, `cad_apply`, `cad_screenshot`).
- **3D Part & Assembly Sync (`Sync 3D` / `sync_pcb_to_3d` / Design-tree Drag-and-Drop & Rename)**: Rename the top-level **Electrical** design (`project.electrical.name`), PCB boards, schematic sheets, nets, or net classes directly in the Design tree (via right-click **Rename**, double-click, or `F2`) or via MCP `rename` (automatically keeping default-named single boards and linked 3D PCB parts in sync). Drag any **Electrical**, **PCB**, or board row from the Design tree onto an **Assembly** row or straight into an active Assembly's 3D viewport (showing a live green 3D PCB ghost preview with collision detection)—or right-click and choose **Add to assembly** / **Sync to 3D part**—to create/reuse the linked native v4 3D **Part** (`pcbBoardId`) and insert an occurrence in one undo step. Both the synced Part and any Assembly containing it automatically render the PCB's 3D copper traces, pads, vias, and components in the 3D viewport (while still supporting mates, collision sweeps, `cad_measure`, and `.step`/`.stl`/`.3mf` export); assembly overlays use lightweight flat outer-layer copper geometry, omit buried inner layers and stroke silkscreen, and keep component picking active while preserving full raised copper, barrels, silkscreen, and net picking in standalone 3D PCB view. Validated end-to-end by [the ESP32 regression](../tests/esp32_servo_stress.flex) (23-component ESP32-S3 USB-C + Li-Ion BMS + UART serial servo board with 0 ERC/DRC errors and STEP assembly export).

## Bill of Materials (BOM) & COTS Component Lists

PuppyCAD provides a unified Bill of Materials (`src/bom.flex`) across both native v4 `.pcad` (text IR, JSON and binary containers) and Studio/Biscuit `.pcad` documents:

- **Sourcing & COTS Metadata**: Parts, Assemblies, Servo Actuators (`assembly.data.actuators[]`, e.g. smart servos), PCB Boards (`electrical.boards[]`), Electrical Components (`electrical.components[]`), and standalone `project.bom.items[]` entries accept `procurement` (`"manufactured"` | `"purchased"`), `manufacturer`, `part_number` (MPN), `supplier`, `supplier_sku`, `material`, `category`, `description`, `unit_cost`, `datasheet`, `notes`, `exclude_from_bom`, and cross-links (`part_id`, `actuator_id`, `component_id`).
- **Smart Aggregation**: Counts assembly occurrences per part, deduplicates synced `pcbBoardId` parts against their PCB board line and actuator-linked STEP models, collapses components on `purchased` boards, groups identical actuators by MPN/model and identical electrical parts by value/footprint/MPN, and computes `purchasing_identity` (`"declared"` vs `"unresolved"`) plus integer-cent unit and extended totals.
- **Interactive BOM View (`BOM` toolbar pill / Design tree `BOM` row)**: Opens a full-viewport table with **All / Mech / Elec / Hardware** filters, color-coded kind badges, sourcing status, **Mass** column (showing `?` in amber when mass is unknown or partial), cost and mass/CG summary footer, detail drawer mass breakdown, **Make/Buy** toggle, **+ Item**, **Show** (cross-navigates to 3D Part / PCB / Circuit), and one-click **Export CSV**.
- **Mass Properties, Center of Gravity & Weight Distribution (`src/mass-geometry.flex`, `src/mass-properties.flex`)**:
  - **Closed-Solid Integration**: Computes volume and centroids directly from each closed solid's triangulated mesh in `f64` using signed tetrahedra relative to a local vertex origin, correctly handling holes, cavities, multi-body parts, and scaled/mirrored occurrences. The motion simulator's 25 kg per-body bounding-box cap remains separate from engineering mass reports.
  - **Material Density Library**: Built-in nominal densities (kg/m³, case-insensitive) cover `aluminum`/`aluminium` (`6061`, `6061-T6`: `2700`, `7075`/`7075-T6`: `2810`, `5052`: `2680`), `steel`/`spring steel` (`7850`), `stainless steel` (`304`/`316`: `8000`), `cast iron` (`7200`), `brass` (`8500`), `copper` (`8960`), `titanium` (`4500`), `carbon fiber`/`cfrp` (`1600`), `abs`/`abs plastic` (`1040`), `pla`/`pla matte` (`1240`), `petg` (`1270`), `nylon` (`1150`), `delrin`/`pom`/`acetal` (`1410`), `tpu` (`1210`), `silicone` (`1150`), `ptfe`/`teflon` (`2200`), `polypropylene`/`pp` (`905`), `hdpe` (`950`), `rubber` (`1100`), `wood` (`600`), `acrylic`/`pmma` (`1180`), `polycarbonate`/`pc` (`1200`), `glass` (`2500`), and `fr4`/`fr-4` (`1850`). Non-preset material names (such as `glass`, `titanium`, `stainless steel`, `polycarbonate`, and `Aluminum 6061`) are preserved verbatim by `create_part`, `insert_occurrence`, and `set_appearance`. Generic labels (`plastic`, `default`, `fabric`, `elastomer`, `metal`) intentionally have no default density and emit `unknown_material` warnings.
  - **Purchased-Item Rule & Overrides**: Purchased items never infer mass from their casing/display material (emitting `purchased_unknown_mass` warnings until resolved). Explicit positive `massKg` (unit mass) and `densityKgM3` overrides (up to `1000000000` with at most six decimals, or `null` to clear) resolve in order `instance` → `BOM line / source` → `part`, with `massKg` always taking precedence over `densityKgM3` and material density.
  - **Totals, CG & Distribution**: `massComplete` is `true` only when every BOM unit has a known mass and there are zero quantity mismatches; otherwise `totalMassKg` is `null` while `knownMassKg` and `warnings[]` remain visible. Reports include `totalVolumeMm3`, `centerOfMassMm` (or `locatedCenterOfMassMm` when unmodeled items have `unlocatedMassQuantity > 0`), `byKind`, `byCategory`, `balance` (`boundsMm`, `cgFraction`, `spanBalancePercent`), `lines[]`, and (on `include_mass`) `occurrences[]`.
- **CLI, Exports & MCP APIs**:
  - [Motor analysis](motor-analysis.md) covers the **MRC → Motor** tab, project measurements, nine individual studies and the coupled `cad_analyze` report with `kind: "motor"`.
  - [Vehicle dynamics](vehicle-dynamics.md) covers suspension studies, live controls, `cad_analyze` with `kind: "vehicle"`, and the assumptions behind the reported wheel forces.
  - See [Simulation & Optimization](simulation-and-optimization.md) for the native 4-phase engineering stack (`shell_audit`, `section_props`, `beam_fea`, `size_opt`, `solid_fea`, `topo_opt`, `aero` + 3D LBM LES CFD, `crash` explicit dynamic FEM), `totalSurfaceAreaMm2` / `inertiaTensorKgM2` mass outputs, `--project FILE analyze KIND [SPEC]`, `cad_analyze` MCP tool, `structural`/`aero` product requirements, and `--cg-overlay` / `--audit-overlay` / `--stress-overlay` viewport renders.
  - `cad_query(include_bom_usage=true, optional assembly)` and `puppycad --live query --bom-usage` report [unassigned items and mismatched quantities](product-requirements.md#bom-usage).
  - `cad_query(include_bom=true, optional assembly)` and `puppycad --live query --bom` (or `--project FILE query --bom`) return the full structured `puppycad-bom-1` report annotated with `unit_mass_kg`, `extended_mass_kg`, `known_mass_kg`, `mass_source`, `volume_mm3`, `density_kg_m3`, `center_of_mass_mm`, `unknown_mass_quantity`, `mass_warning`, and summary mass/CG fields.
  - `cad_query(include_mass=true, optional assembly)` and `puppycad --live query --mass` (or `--project FILE query --mass`) return the structured `puppycad-mass-1` `massProperties` report (with `lines`, `occurrences`, `byKind`, `byCategory`, `balance`, and `warnings`).
  - `cad_apply` supports `set_mass` (`target`/`instance`/`part`/`actuator`/`board`/`component`, `massKg`, `densityKgM3`, `material`; `null` clears), `set_bom_meta` (including `instance`, `massKg`, `densityKgM3`), `add_bom_item`, `remove_bom_item`, `open_bom` (`filter`: `"all"` | `"mech"` | `"elec"` | `"hardware"`), and optional `massKg`/`densityKgM3`/sourcing fields on `create_part`, `insert_occurrence`, and `add_component`.
  - `--export` / `cad_export` supports `.bom.csv` (including `unit_mass_kg,extended_mass_kg,mass_source,mass_warning`), `.csv`, and `.bom.json` for both native v4 and Studio `.pcad` files.

## Mechanical Rules Check (MRC) & Connection Spec

The [mechanical checks guide](mechanical-checks.md) explains how to set up
clearance, tolerance, contact, joint, motion, access, pinch and ground checks.
See [axial assembly and bearing fits](mechanical-checks.md#axial-assembly-and-bearing-fits)
for staged insertions, worst-case diametral fits and axial shoulders.
Use [`--gear-profile`](gear-profiles.md) to generate external or internal
involute spur gear boundaries.

PuppyCAD includes a native Mechanical Connection Spec & Mechanical Rules Check engine (`src/mrc.flex`) mirroring `Netlist → ERC → PCB DRC` for 3D mechanical assemblies:

- **Schema (`project.mechanical`)**:
  - `rules`: `{ minClearanceMm, toleranceMm, seatingToleranceMm, alignmentToleranceMm, minWallMm, checkSupport, checkPhysicalContact, maxContactGapMm, checkBom, checkRevoluteJoints, checkPrismaticJoints, requirePhysicalConnections, checkCables, minCableConnections, minCableBendRadiusMm, checks }`
  - `interfaces[]`: named part mount interfaces (`partId`, `name`, `kind`: `"bolt_pattern"` | `"slot"` | `"bore"` | `"face"`, `role`: `"clearance"` | `"thru"` | `"threaded"` | `"insert"` | `"bore"` | `"boss"` | `"shaft"`, `thread`: `"M2"`..`"M5"`, `holeDiameterMm`, `thicknessMm`, `origin`, `axis`, `uAxis`, `holes` / `grid` / `boltCircle`)
  - `jointTypes[]`: reusable custom rotating-joint specifications (`id`, `name`, `radial`: `"bore_and_shaft"` | `"bearing_pocket"` | `"integrated_boss"` | `"flexure"` | `"none"`, `retention`, `retentionNote`, `shear`: `"single"` | `"double"` | `"exempt"`, `drive`, `bearingMpn`, `bearingCount`, `bushingMpn`, `fastener`, `boreDiaMm`, `shaftDiaMm`, `minWallMm`, `minClearanceMm`, `maxGapMm`, `minHubRatio`, `allowZeroGap`, `flanged`, `bomHardware`: `[{ match, qty }]`)
  - `connections[]`: assembly-level mechanical links (`assemblyId`, `name`, `kind`: `"bolted"` | `"horn_drive"` | `"press_fit"` | `"bearing_bore"` | `"clamp"` | `"revolute_joint"` | `"prismatic_joint"` | `"cable"`, `a` / `b`: `{ instanceId, interface }`, `mateId`, `pivot` (built-in preset `"bearing_pivot"` | `"bushing_pivot"` | `"shoulder_bolt"` | `"clevis_pin"` | `"servo_direct"` | `"print_in_place"` | `"living_hinge"`, inline `"custom"`, or a `jointTypes[]` name/id), `fastener`, `maxGapMm`, `allowContact`, `allowOverlap`, plus optional per-connection overrides from `jointTypes[]`)
  - [Modeled screw threads](mechanical-checks.md#modeled-screws-and-tap-drills) link a nominal screw to a specific drilled pilot at `b.holeIndex`. Optional `withdrawalMm` describes the service stroke. An `invalid_thread_engagement` error keeps the ordinary collision test active. `measure --mesh` reports raw, verified thread and other overlap counts separately.
- **Logical & 3D Physical Checks**:
  - **MRC-L**: `missing_interface`, `thread_mismatch`, `role_incompatible`, `hole_count_mismatch`, `unsupported_part` (BFS reachability from grounded/world-mated instances; when `requirePhysicalConnections: true`, traverses only declared `connections[]`), `unspecified_revolute_joint` (when `checkRevoluteJoints: true`), `unspecified_prismatic_joint` (when `checkPrismaticJoints: true`), `missing_cable_connections`, `missing_pivot_strategy`, `unknown_joint_type`, `missing_axial_retention`, `bom_fastener_shortage`, `bom_joint_hardware_shortage`, `cantilever_pivot_wobble` (warning), `missing_torque_coupling` (warning), `undriven_revolute` (warning)
  - **MRC-P (BVH Mesh & Solid Probing)**: `axis_misaligned`, `seating_gap`, `pivot_pinch_risk`, `unbridged_pivot_gap`, `hole_misaligned`, `missing_clearance_hole`, `missing_bore`, `bore_undersized`, `insufficient_wall` (radial solid-wall check around clearance/bore holes), `target_missing_material` (engagement depth probe into `"threaded"`/`"insert"`/`"boss"`/`"shaft"` targets), `guide_misaligned`, `mesh_collision`, `insufficient_clearance` and `tolerance_clearance`. MRC checks static meshes and searches between poses in joint and animation sweeps.
- **Interactive MRC Visualizer (`MRC` toolbar pill, `src/mrc-viz.flex`)**: Opens a split-pane mechanical diagnostics & netlist workspace with filters and views (**All / Err / Conns / Cols / Joints / Graph / Rules / Gaps**), **Sweep Joints** toggle, **Back to 3D**, live 2D cross-section joint stack-up blueprints in the right-hand inspector (`bearing_pivot`, `clevis_pin`, `bushing_pivot`, `shoulder_bolt`, `servo_direct`, `print_in_place`, `living_hinge`, and rigid joints), an interactive pannable 2D **Machine Netlist Graph** (`Kinematic` / `All Nodes` modes), and clickable live rule toggles & tolerance steppers in **Rules**.
- **Live Coupled Assembly Dragging (`src/viewport-input.flex`, `src/couplings.flex`, `src/coupled-drag.flex`)**: Dragging any revolute-mated part in the 3D viewport—including passive/slave coupled joints (such as `GripperJawL`) and `four_bar` coupler links (`AckermannTieRod`)—resolves its hinge (redirecting coupler links to their input crank) and live-animates the full `gear` / `four_bar` mechanism in real time on the GPU via per-occurrence finite-pole rigid shader transforms with physical reach, toggle, and actuator `commandRange` stops (5-step bisection), committing a single solved pose on release while blocking free 3D translation of any `fixed` or `grounded` part (and moving synced PCB 3D overlays together with their dragged connected component).
- **CLI & MCP APIs**:
  - `cad_query(include_mrc=true, sweep_joints=true|false, require_joint_specs=true|false, optional animation, optional samples)` and `puppycad --project FILE query --mrc [--require-joint-specs] [--sweep] [--animation NAME] [--samples N]` (or `--live query --mrc`) return the structured MRC report (`status`, `errorCount`, `warningCount`, `checkedConnections`, `passedConnections`, `checkedPairs`, `jointCoverage`, `cableConnections`, `checks[]`, `clearanceCount`, `collisionCount` with per-collision bounding-box `overlapMm`/`overlapBoxMm`, `floatingCount`, `floating[]` physical-contact BFS gaps for parts > `maxContactGapMm` from grounded chassis, `issues[]`, `connections[]`, `collisions[]`, `rules`, `jointTypes[]`, `graph`).
  - Use `--sweep` to exercise each unlocked revolute and prismatic mate. Add `--animation NAME` to check a kinematic clip. `sweepSamples` counts solved poses including keyframes, `sweepIntervals` counts paths and `sweepProbes` counts adaptive checks. A failed solve or an unresolved path produces an error and `sweepComplete: false`.
  - `puppycad --project FILE render OUT.png --mrc-overlay` renders a visual defect overlay coloring colliding parts red, floating/disconnected parts yellow, both orange, and clean connected parts slate.
  - `cad_measure(mesh=true)` performs an exact BVH triangle-mesh overlap scan across assembly instances (`overlapCount`, `overlaps[]`).
  - `cad_apply` supports `set_mech_rules`, `add_mount_interface`, `remove_mount_interface`, `add_mech_connection`, `remove_mech_connection`, `auto_route_cables`, `add_joint_type`, `remove_joint_type`, and `open_mrc` (`filter`: `"all"` | `"errors"` | `"conns"` | `"collisions"` | `"joints"` | `"graph"` | `"rules"` | `"gaps"`, `graph_mode`: `"kinematic"` | `"all"`, `select`, `sweep_joints`).

### Scale, STEP Uncapping, 3D Pipe Sweeps & Standard Hardware
- **Scale & STEP Limits**:
  - `meshBudget` supports `"default"`, `"large"` (`100,000` tris / `65,536` verts / `40M` work, or `131,072` tris in smooth-circle render mode), and `"xl"` (`1,048,576` tris / `524,288` verts / `100M` work) via `set_mesh_budget`. The text IR and 3MF file size limits still apply.
  - **Faceted solids** use a spatial hash to check distinct vertices at the 100 nm weld tolerance. The SDK's indexed topology code skips the split search for fully paired edges and checks unmatched edges for T-junctions.
  - **Adaptive Circle Render Tessellation (`pc_circle_smooth_render`)**: Enabled in PuppyCAD's GUI and `--render` paths so `circle` primitives render smoothly (`16..48` segments scaled by radius, while keeping `polygon` shapes, edge-referenced chamfers/fillets, and CLI `--export` exact).
  - STEP export and import (`import_step`) support payloads up to `64 MiB` and `256` assembly occurrences.
- **3D `pipeSweep` (`add_pipe_sweep`)**:
  - Sweeps a circular profile (`diameterMm` or `outerDiameterMm`, `segments` 6–32) along a 3D polyline with optional `innerDiameterMm` or `wallMm` for native hollow tubes (watertight annular end caps and reversed inner walls) and optional `bendRadiusMm` (5-point quadratic Bezier corner bend) using Bishop parallel-transport frames.
- **Standard Hardware Library (`add_hardware`)**:
  - Generates standard fasteners and motion hardware (`screw`, `shoulder_screw`, `nut`, `spacer`/`standoff`, `bearing`, `hub`) with BOM metadata.

### 4-Layer PCB, KiCad `.kicad_mod` Import, Fab-Ready DRC, 3D Models & Fabrication Export
- **4-Layer Stackup (`F.Cu` / `In1.Cu` / `In2.Cu` / `B.Cu`)**:
  - `set_board_stackup` configures 2- or 4-layer stackups, board thickness, and copper weights; DRC, Union-Find connectivity, 2D rendering, 3D rendering, and the interactive **Layers** popover (`open_pcb(layer="In1.Cu"|"In2.Cu", visibleLayers=...)`) all operate across the 4 copper layers.
- **KiCad Footprint Import & Mezzanine Land Patterns**:
  - `import_footprint` parses `.kicad_mod` S-expression footprints into native PCB footprints.
  - `add_land_pattern` generates parametric SMD/THT footprints including `rowPair` mezzanine connector arrays.
- **Per-Footprint 3D Models (`set_footprint_model`)**:
  - Attaches custom 3D package geometry from `stlPath` (binary or ASCII `.stl`), `stepPath` (faceted `.step`), `partId` (native project part), inline `vertices`/`triangles`, or multi-material `parts` (`[{color, material, vertices, triangles}, ...]`), with `offsetMm`, `rotationDeg`, `scale`, `color`, and `material`. Rendered in 3D PCB view & assembly overlays and emitted in `.kicad_pcb` exports.
- **Native Gerber / Excellon / CPL / BOM Fabrication Export (`export_pcb_fab` / `--export-fab`)**:
  - Exports RS-274X Gerbers (`F_Cu.gtl`, `B_Cu.gbl`, `In1_Cu.g1`, `In2_Cu.g2`, `F_Mask.gts`, `B_Mask.gbs`, `F_Paste.gtp`, `B_Paste.gbp`, `F_SilkS.gto`, `B_SilkS.gbo`, `Edge_Cuts.gm1`), Excellon drill files (`PTH.drl`, `NPTH.drl`), Pick-and-Place (`cpl.csv`), BOM (`bom.csv`), and `fab-manifest.json` via `cad_apply(op="export_pcb_fab")` or `puppycad --export-fab INPUT.pcad OUTDIR`.
- **Keepouts, Registration Checks & Fab-Ready DRC**:
  - `add_keepout` and `add_registration_check` define board keepout zones and board-to-board connector registration pairs.
  - DRC reports `min_drill_violation`, `keepout_violation`, `courtyard_overlap`, `diff_pair_skew`, `diff_pair_layer_change`, `silkscreen_off_board`, `silk_off_board`, `silk_over_pad`, `silk_overlap`, and `mezzanine_misaligned`.
  - **Silkscreen Label Constraint Solver (`src/pcb-silk-solver.flex`)**: Shared across 2D PCB, 3D PCB preview, Gerber export (`F_SilkS.gto` / `B_SilkS.gbo`), and DRC; automatically places unlocked component reference labels around their pads/bodies while avoiding board edges, pads, vias, mounting holes, component bodies, board-level silkscreen texts, and each other (via MRV + iterative relaxation + 1-step cascading), while honoring explicit `ref_at`, `ref_rot`, `ref_size`, `ref_locked`, and `hide_ref` placement overrides.
- **PDN DC Resistance Solver**:
  - `cad_query(include_pdn=true, pdn=...)` runs a 4-layer copper SOR DC resistance solver across traces, copper pours, and via links (`resistanceMohm`, `activeCells`, `viaLinks`, `iterations`).

### Exact BVH Clearance, Plug-Approach Keepouts, 2D Cross-Section Slicer & Studio Render
- **Exact BVH Clearance (`cad_measure(clearance=true)`)**:
  - Use `cad_measure(a=..., b=..., clearance=true)` or `puppycad --project FILE measure A B`. Read `minClearanceMm` and `meshOverlapping` for the evaluated solids. `minGapMm` and `overlapping` describe their bounding boxes.
- **Plug-Approach Keepouts**:
  - MRC checks `plug_approach` / `keepout` / `cable_port` 12-triangle clearance prisms via BVH overlap (`plug_approach_blocked`), automatically exempting the cable and plug instances bound to that port.
- **Cable Connection Requirements & Constant-Length Live 3D Flex Cables (`src/mrc.flex`, `src/cables.flex`)**:
  - Parts declare `kind: "cable_port"` interfaces with `connectorType`, `required` (default `true`), outward `axis`/`uAxis`, and optional `size` keepout prism.
  - Assemblies declare `kind: "cable"` connections between two `cable_port` endpoints with physical `lengthMm` (optional constant cut length), `maxLengthMm`, `minSlackMm`, `minBendRadiusMm`, `connectorType`, optional rigid `cableInstanceId` / `plugInstanceAId` / `plugInstanceBId`, `guides` (`[{instanceId, point, fixed?, anchored?, maxOffsetMm?}]`, where `fixed: true` anchors a physical clip, `anchored: true` checks surface proximity against `maxOffsetMm` / `rules.maxCableGuideOffsetMm` / default `8.0 mm`, and unpinned guides represent soft slack loops that straighten under tension), and `flex: true` / `ribbon: true` / `bendMm` / `diameterMm` / `color`.
  - When `lengthMm` is set on a `flex: true` cable, `puppy_cable_eval_curve` solves for constant physical arc length (`arcLengthMm ≈ lengthMm`) via slack bisection: moving ports closer deepens the outward slack loop, moving them farther pulls the cable straighter, and exceeding `lengthMm` pulls the cable taut. When any interior point of a physical `lengthMm` cable would intersect a solid part, a real-time PBD inextensible-rope solver + 3-point bend-radius constraint (`minBendRadiusMm`) + geodesic taut evaluator wraps the cable cleanly around the cached per-instance BVH geometry without penetration, setting bit `8` on the curve stats flags (`flags & 8`) so MRC can detect fallback wrapping.
  - When `mechanical.rules.checkCables` is `true`, MRC enforces `unconnected_cable_port`, `cable_connector_mismatch`, `cable_overstretched` (checking `tautLengthMm <= lengthMm` and `arcLengthMm <= maxLengthMm`, both static and across `sweep_joints` / `animation` sweeps), `cable_bend_radius` (against `minBendRadiusMm` or `rules.minCableBendRadiusMm`, default `6.0 mm`), `cable_collision` (BVH check of swept flex cables against assembly parts, with `[0.5..2.5 mm]` end stubs exempting only each port's own body so close neighbor bodies are still caught), `cable_port_buried` (error probing `+0.35 mm` / `+1.5 mm` along exit axis and checking neighbor containment), `cable_port_detached` (warning, or error when `strictCableSeating: true`, checked against `cablePortSeatToleranceMm`, default `2.5 mm`), `cable_guide_missing_instance` (error), `cable_guide_buried` (error), `cable_guide_detached` (warning, or error when `strictCableSeating: true`, checked when `g.maxOffsetMm > 0`, `rules.maxCableGuideOffsetMm > 0`, or `g.anchored: true` [default `8.0 mm`]), `cable_forced_wrap` (warning, or error when `strictCableRouting: true`, when `(flags & 8) != 0`), `cable_insufficient_slack` (warning), `missing_cable_body`, and `cable_endpoint_detached`, while excluding cables from structural support reachability. MRC reports `lengthMm`, `tautLengthMm`, `arcLengthMm`, and `slackMm` on each cable connection.
  - **3D Cable Autorouter (`src/cable-autorouter.flex`)**: Exposed via `auto_route_cables` (`cad_apply` / `--project FILE apply` / `--live apply` / MCP) and CLI `puppycad --project FILE route-cables [SPEC_JSON_OR_FILE] [--save]` (accepting stdin `-`, inline JSON `{...}`, or a JSON file, plus optional `spec.save: true`). Supports `assembly`, `cables`, `snapPorts`, `fixBadPorts` (default `true`), `clearanceMm`, `minSlackMm`, `maxGuides` (`1..8`), `anchorToSurface`, `maxGuideOffsetMm`, `animations`, `sweepSamples` (`3..33`), `autoLength` (default `true`), and `preserveExisting`. Uses Tier-1 single-guide radial sweeps, 3D A* and radial bypasses, surface anchoring, chord-fraction swept-pose routing across animation clips, and taut-plus-slack length sizing with a post-sizing swept fallback.
  - `src/cables.flex` renders `flex: true` cables (multi-segment G1 Hermite splines through `guides`, as cylindrical jackets or 3-conductor parallel-transport ribbons) in 3D using a 96-slot curve cache, compiled flat cable plan (`puppy_cables_ensure_plan`), per-cable packed vertex buffer cache, and staging VBO; updates them live during animations and interactive joint/assembly drags; filters rendered cables and live cable alerts by endpoint visibility (`vis_a && vis_b`) during subsystem masking while keeping cables hidden when exploded; enforces physical cable-tension stops (`tautLengthMm <= lengthMm`, stopping at the taut boundary on hinge/coupled drags and swinging along a circular leash arc on free translation drags); highlights constraint violations in real time (bright red when overstretched/taut-clamped, crimson when bent below `minBendRadiusMm`, amber when below `minSlackMm`); and surfaces live cable alerts in the viewport drag status bar.
  - During rigid motion the fixed-point cable cache composes rotation and translation before converting to micrometres. It compares both transformed ends with the current connector origins, including offsets in the port frames. If either end differs at micrometre resolution, PuppyCAD solves the curve again so its length, bend and contact checks describe the displayed jacket.
- **Interactive 3D Section View (`src/section-view.flex`, `set_section`)**:
  - Right-click any 3D face (Part or Assembly) and choose **Section view** (or **Add section cut** when already active, up to **4 simultaneous section cuts**) to clip the 3D viewport in real time via `StudioBlock.clip_plane0..3` in `libs/render/shaders/studio-fragment.seta`.
  - Renders solid hatched cross-section caps per part with alternating hatch angles (`lo == 7`), crisp dark cut outlines (`lo == 9`, mutually trimmed by other active planes), automatic bright-red interference/overlap caps (`lo == 8`) where distinct bodies intersect on a section plane, per-plane colored borders and 3D drag arrow gizmos, and a floating bottom Section bar (numbered plane tabs when >1 cut is active, offset slider, `−` / `+`, **Flip**, **Del**, **Exit**). Also controllable via `cad_apply` `set_section` (`active`, `add`, `slot`, `remove`, `originMm`, `normal`, `offsetMm`, `flip`).
- **2D Cross-Section SVG Slicer (`export_section` / `include_section`)**:
  - Slices assembly meshes on an axis-aligned plane (`x`, `y`, or `z`) into a 2D SVG cross-section (`export_section` via `cad_apply`, `include_section` via `cad_query`).

### Design and Studio lighting

The switch below **Views** changes lighting on the current 3D scene.
**Design** is the default for editing. **Studio** uses a warmer sun, three
rectangular lights, reflections, a shadow map and a filtered colour pass.
The first Studio switch builds a reflection map shared across edits. A custom
viewer background takes precedence over both presets. The application
keeps full-resolution geometry, the current projection, selection,
visibility, motion and up to four active section planes. Changing lighting
does not create an undo step or modify the document.

The [viewport adapter](../src/viewport-scene.flex) builds a node for each
nonempty evaluated occurrence. Repeated translated meshes with matching
vertices and corner normals can share geometry. Camera changes, rigid
motion, clipping and lighting only update scene state. Picking continues
to use the original CAD coordinates. Face highlights, sketches, cables,
board detail and section caps draw against the same depth buffer.
Dedicated drawing, PCB, slicer and drive views keep their own passes.
Deformed vertices and models outside the engine's limits use the CAD
surface pass. The switch is visible when the retained scene is active.

For a single capture, pass `--studio` or `--design` to `--render`, a live
screenshot or a recording. The `studio` boolean on `cad_screenshot` and
`cad_record` has the same effect. Omit it to keep the current lighting.
Live status and the PNG render result include `viewport.preset` and
`viewport.retained`. When active, the same object reports part and
visible counts, geometry and instance bytes uploaded in the last frame,
transform updates, draw calls and shadow updates.

### WebAssembly Browser Build & FlexDB Storage
- **Build Target (`flexscript build --target wasm32`)**:
  - Compiles `main.flex` (`src/web-entry.flex` entrypoints `puppy_web_open`, `puppy_web_step`, `puppy_web_save`, `puppy_web_export`) to `workdir/flexscript/web/puppycad.wasm` using `--target wasm32` with the browser modules from the SDK's `platform/wasm` directory.
  - Compiles `server/web-server.flex` to `workdir/flexscript/puppycad-server` (native Linux x86-64 binary using `libs/db/flexdb.flex` and `lib/net.flex`).
  - Copies the browser files into `workdir/flexscript/web/` and the SDK adapters into its `engine/` subdirectory. Deploy the whole directory. The offline viewer packer embeds those adapters alongside the compiled module.
- **Browser Runtime (`web/puppycad-host.js`)**:
  - Implements the `{ flex }` WASM ABI: in-memory POSIX VFS syscalls, SDL2 window/pointer/keyboard/wheel/cursor/clipboard FFI, WebGL2 FFI (translating `#version 450 core` / `330 core` shaders to `#version 300 es`), and Canvas2D FreeType/HarfBuzz/Fontconfig glyph rasterization.
- **Dual Storage (`web/storage.js` & `server/web-server.flex`)**:
  - **Browser (IndexedDB)**: stores `.pcad` project blobs locally in `puppycad-local-v1` (`projects` object store) for offline browser editing.
  - **Server (FlexDB + Multiplayer SSE Hub)**: `puppycad-server [--host 127.0.0.1] [--port 8080] [--db workdir/puppycad.flexdb] [--web workdir/flexscript/web] [--seed FILE.pcad ...]` stores `.pcad` blobs in `projects` and catalog/revision metadata + PNG thumbnails in `project_meta`, exposing `GET /api/health`, `GET /api/events`, `GET /api/projects[?q=&domain=&live=&sort=]`, `GET|PUT|DELETE /api/projects/<id>`, `GET|POST /api/projects/<id>/meta`, `GET|PUT /api/projects/<id>/thumbnail`, `POST /api/projects/<id>/duplicate`, `POST /api/projects/<id>/presence`, and SSE live rooms `GET /api/projects/<id>/events`.
- **Project Catalog & Multiplayer Mode (`web/app.js`, `src/web-entry.flex`)**:
  - Click **Catalog** (or press **Ctrl+K**, or open `/?catalog=1`) to browse, search (`name`, `description`, `tags`, `summary`), filter (`All`, `3D`, `PCB`, `Live Now`), sort, inspect live peer counts, edit metadata, duplicate, delete, or create/import server-hosted designs with auto-captured 360×220 thumbnails.
  - Open `/project/<id>?live=1` (legacy `/?project=<id>` links also canonicalize to `/project/<id>`, and web-created designs receive random project IDs) or toggle **Live ON** in the **Live** pill to join the room's real-time SSE channel: remote edits from collaborators or AI agents hot-swap in-place via `puppy_web_sync_doc` without resetting the camera and record into the **Edit History** sidebar with `Agent`/`You` badges; local edits auto-push to FlexDB.
  - Connect an AI agent directly to the server via `puppycad --mcp --server http://127.0.0.1:8080 --project <slug>` (adds `cad_catalog_list` & `cad_catalog_open` plus all `cad_status`/`cad_inspect`/`cad_query`/`cad_measure`/`cad_apply`/`cad_set_doc`/`cad_export` tools) or one-shot CLI `puppycad --live --server http://127.0.0.1:8080 --project <slug> catalog|status|inspect|query|measure|apply|set-doc`.
- **Verification**:
  - `flexscript verify server/verified.flex --no-trusted` checks 26 proof roots without trusted assumptions. These cover the auth/OAuth/ACL scope policy bitmask kernel, optimistic revision locking, slug and OAuth redirect URI validators, overflow-free HTTP chunk/decimal parsing and buffer growth math, hex and base64url byte-memory encoders/length bounds, and constant-time equality kernels wired directly into `server/auth.flex`, `server/crypto.flex`, `server/mcp.flex`, and `server/web-server.flex`.
  - `flexscript test tests/web_flexdb.flex tests/web_browser.flex tests/mcp_service.flex -v` tests static and WASM serving, FlexDB inline and external blobs across restarts, headless Chromium with WebGL2 and WebGPU, and the remote MCP HTTP service, OAuth 2.1/PKCE, ACL isolation, revision conflicts, artifacts, and graceful `SIGTERM` shutdown.
  - `flexscript test tests/multiplayer_catalog.flex -v` tests catalog search, filters, metadata, thumbnails, duplication, live CLI/MCP edits and SSE broadcasts for document updates and presence.
- **Production Remote MCP Service (`server/crypto.flex`, `server/auth.flex`, `server/mcp.flex`, `server/web-server.flex`, `src/mcp-server.flex`, `deploy/`)**:
  - **Streamable HTTP MCP (`/mcp`, spec `2025-03-26`)**: `POST /mcp` (JSON-RPC 2.0 `initialize` with `Mcp-Session-Id`, `notifications/initialized` -> `202`, `ping`, `tools/list` with `readOnlyHint`/`destructiveHint`/`idempotentHint` annotations, `tools/call`), `DELETE /mcp` (session close), and strict `Origin` checks when `--allowed-origin` is set.
  - **Sandboxed One-Shot Execution (`puppycad --mcp-exec --project FILE --sandbox-dir DIR`)**: executes `cad_status`, `cad_inspect`, `cad_query`, `cad_analyze`, `cad_measure`, `cad_check_requirements`, `cad_apply`, `cad_set_doc`, headless zero-X11 EGL `cad_screenshot` (returning inline base64 `image/png`), format-allowlisted `cad_export`, and `cad_export_fab` in isolated child processes (`pipe2`, `close_range`, signal reset, `SIGKILL` wall-clock timeout) while rejecting host-path ops (`import_step`, `import_footprint`, `export_pcb_fab`, `export_section`, `save`, file-path `set_footprint_model`, and raw `input`/`output` paths).
  - **Auth, OAuth 2.1 & Tenancy**: enabling `--auth-token` / `--auth-required` / `PUPPYCAD_AUTH_TOKEN` protects `/mcp` and `/api/*` using SHA-256 hashed Bearer API keys (`POST /api/keys`, `DELETE /api/keys/<prefix>`), browser session cookies (`POST /api/auth/session`, `POST /api/auth/logout`, `GET /api/auth/me`), and built-in OAuth 2.1 + PKCE (`S256`) + Dynamic Client Registration (`/.well-known/oauth-protected-resource`, `/.well-known/oauth-authorization-server`, `/oauth/register`, `/oauth/authorize`, `/oauth/token`). Local mode without auth flags remains open for development and existing test suites. Pass `--token` (or `PUPPYCAD_TOKEN`) with `puppycad --mcp --server URL` / `--live --server URL`.
  - **Artifacts, Snapshots, Optimistic Locking & Sharing**: exports are stored in FlexDB with short-lived SHA-256-hashed download tokens (`GET /api/artifacts/<token>/<filename>`); `PUT /api/projects/<slug>` and `cad_apply`/`cad_set_doc` honor `If-Match` / `X-Expected-Revision` / `expected_revision` (returning `409 Conflict` when stale) and retain the last 10 snapshots (`GET /api/projects/<slug>/revisions`, `POST /api/projects/<slug>/revert`, `cad_revisions`, `cad_revert`). Read-only sharing uses `POST /api/projects/<slug>/share` (`cad_share`), `/share/<token>`, and `GET /api/share/<token>`.
  - **Operational Hardening & Deploy**: `server/web-server.flex` decodes HTTP/1.1 `Transfer-Encoding: chunked`, reclaims per-request arena memory with `m_mark`/`m_reset`, supports 256 hub/SSE slots, ignores `SIGPIPE`, shuts down cleanly on `SIGTERM`/`SIGINT` via `signalfd4` to flush FlexDB, and prunes expired tokens/artifacts/sessions periodically. Container deployment assets live in `deploy/` (`Dockerfile`, `Caddyfile`, `docker-compose.yml`, `README.md`).
- **Embed Mode & Single-File T3 Viz (`src/web-entry.flex`, `flexscript.json`, `tools/pack_t3_viz.py`)**:
  - On touchscreens, tap to identify a part, drag with one finger to orbit,
    or use two fingers to pan and pinch. A pinch leaves the selection alone.
    In exploded views, picking follows the visible solids, components and copper
    through the same offsets used to draw and frame them. Repack saved HTML
    viewers after rebuilding the WebAssembly module and host.
  - The packer zeroes the gzip timestamps on the project and WebAssembly payloads. A viewer can key a loading preview by the complete packed page without invalidating the preview every time it runs the same packer.
  - The `wasm32` target sets `wasmMaxPages` to 32,767 (2,147,418,112 bytes) for large assemblies. The compiler emits that ceiling into both the module and its allocator. Memory grows on demand, subject to the browser's own limits.
  - `puppy_web_set_embed_mode(1)` hides editor chrome (toolbars, sidebars, view cube, hover raycasts) while keeping Flexscript's `render_orbit_*` controls (left-drag orbit, shift/right/middle-drag pan, wheel/pinch zoom, arrow/view keys), click-to-identify picking with highlight (`puppy_web_picked_label` / `puppy_web_clear_pick`), custom theme background clearing (`puppy_web_set_bg_rgb`), grid toggle (`puppy_web_set_grid`), camera presets (`puppy_web_standard_view`, `puppy_web_set_camera_angles`, `puppy_web_fit`, `puppy_web_set_ortho`), and animation playback/scrubbing (`puppy_web_anim_count`, `puppy_web_anim_name`, `puppy_web_anim_duration_ms`, `puppy_web_anim_set`, `puppy_web_anim_stop`, `puppy_web_set_motion_limits`).
  - Per-part visibility masking and live explode APIs (`puppy_web_part_count`, `puppy_web_part_catalog_json`, `puppy_web_part_name`, `puppy_web_part_set_vis`, `puppy_web_part_set_vis_raw`, `puppy_web_vis_commit`, `puppy_web_vis_reset`, `puppy_web_vis_fit`, `puppy_web_set_explode_offset`, `puppy_web_set_explode`) filter solid draws, detailed PCB scene overlays (via the flat `puppy_pcb3d_scene_parts` index built on upload), live flexible cables (shown when both endpoint instances are visible, hidden while exploded, and evaluated directly in fixed-point `i64` splines/slack/bend with ring-packed vertex buffers and per-cable mesh caching — without PBD solid-obstacle wrapping or software `f64` math in read-only embed mode — keeping consistent embed tessellation across static/live transitions so `smart == 1` cache hits stay warm without re-sweeping), and raycast picks while composing exploded offsets live with any active animation clip (and preserving explode state across clip stop). Batch visibility updates apply per-part flags with `puppy_web_part_set_vis_raw` and recompute `puppy_vis_active` / cable state once via `puppy_web_vis_commit`.
  - **Staged browser loading.** Call `puppy_web_open_stage(0..3, path)` in order. A result of `1` completes a stage, `2` means yield and repeat the same stage, and `0` signals an error. `puppy_web_open_progress()` reports mesh progress. A read-only binary view validates faceted coordinate and index arrays with the regular IR01 reader, then retains their encoded bytes. The fast assembly path decodes one prototype at a time and shares its vertices and 25° smoothed normals across matching instances. Each instance has a preassigned range in the original catalog order, including mirrored and scaled parts. The largest prototype determines the size of the shared scratch buffer. The viewer reuses uploaded solid and PCB data for motion. Parts, mixed assemblies and unsupported views restore full arrays before calling the general mesher. Editor opens, saves and the binary format are unchanged.
  - **Phone startup.** A self-contained page may include a hidden `[data-puppycad-preview]` section with a `[data-open-3d]` button and a `[data-preview-error]` status. Place it outside `#puppy-viz` before the startup script. On mobile devices this section opens first. The page waits for a tap before creating WebGL, decompressing the CAD or compiling WASM. A reload starts with the preview again. When a preview is present, failed startup resolves `window.__puppyVizReady` to `false` and context loss restores the preview. Check the result before binding extra controls. Desktop embeds start directly in 3D. Mobile 3D caps the backing scale at 1.5 and the pixel budget at approximately 800,000, disables multisampling and preserves the last frame while idle.
  - **Realtime GPU motion and precompiled kinematics**. The retained scene copies solver rotations and nanometre translations into per-occurrence poses. PCB and other range-based passes use packed quaternions from the same deltas. Both paths reuse the geometry, while pure-tree assemblies (no couplings/cycles/non-unit scale) compile once via `O(1)` hash-indexed instance/connector lookup into flat kinematic tree and numeric keyframe buffers evaluated with pure-`i64` microdegree trig (`puppy_kin_sin_1e6` / `puppy_kin_cos_1e6`, skipping the redundant `mini_snap` JSON copy when no physics clip is present, and falling back transparently to the JSON solver otherwise). Cable sweep and VBO staging use 64-bit word copies (`puppy_cables_copy64`, `puppy_cables_copy_v28`). WebGL2 caches buffer/VAO binds and uses `gl.bufferSubData` for fixed-size UBO updates, and embed playback ticks at 60 FPS without double-drawing during explode transitions. `puppy_motion_tick`, `puppy_web_draw_now`, `puppy_web_orbit_step`, and `puppy_web_zoom` reclaim per-frame arena allocations via `m_mark`/`m_reset`, `puppy_web_anim_stop` rewinds through `puppy_motion_rewind` to keep the fast kinematic cache warm, and `GUI_WHEEL` coalesces embed-mode wheel ticks through the same arena-bounded path.
  - `python3 tools/pack_t3_viz.py INPUT.pcad OUTPUT.html [--title ...] [--meta META.viz.json] [--yaw 145] [--pitch 14] [--height 460] [--focus SUBSYSTEM] [--explode] [--action ACTION_ID] [--seek-ms MS] [--compresslevel 6]` runs from any working directory, caches the gzip+base64 `puppycad.wasm` payload in a sidecar file keyed by `(size, mtime_ns, level)`, and bundles `puppycad.wasm`, `web/puppycad-host.js`, and the `.pcad` file into a self-contained HTML file usable inline in T3 (`html_preview` / `html_render`) with zero external server dependency. When `--meta` is passed (or `<stem>.viz.json` sits alongside `INPUT`), custom assemblies define their own `subNames`, `subs`, `explode` vectors, `resetLabel`, and curated `actions` (each with `clips`, `startMs`, `stopAt`, `playing`, or `reset: true`). For Shepherd assemblies (built with `python3 tools/make_shepherd_full_viz_pcad.py`, which upgrades the legs to the 28 mm rearward-knee Deep-Concept geometry with `160°` knee / `155°` hip limits, retargets `Walk` via 6-DOF leg and parallel ankle pushrod IK, and validates every keyframe against mate joint limits before packing), it automatically wires `Normal`/`Explode` easing, subsystem toggles (`All`, `Head`, `Torso`, `Hip`, `Arms`, `Legs`), and curated motion actions with joint limits always enforced (`limits=1`: `Ass-to-Grass`, `Raise Up`, `Walk`, `Service`, `GPU Swap` on the upgraded full assembly). The wrapper pauses `requestAnimationFrame` when idle, hidden, or scrolled offscreen (waking via `onEvent` / `wake()`), handles `webglcontextlost` and fatal WASM traps with an explicit error banner, and reserves top-right clearance (`#sub-bar{padding-right:40px}`) for T3's inline expand icon. The reproducible `shepherd-viz` skill wrapper lives at `designs/shepherd/.agents/skills/shepherd-viz/` (manifest-cached in `workdir/shepherd-150/puppycad-web/viz-cache/`).
  - For a model that spreads far beyond its assembled size, set `"fitExplode": true` in the viewer’s `.viz.json` file. **Explode** and **Normal** follow the moving parts and keep the viewing angle. The optional `heroZoom` applies to both fitted views. The default keeps the current camera during the animation.
  - `flexscript test tests/embed_viz.flex -v` rebuilds the WebAssembly target automatically and verifies embed chrome stripping, orbit drag, interior click-pick/clear, visibility mask hide/reset and batch updates, live explode/restore, animation seek/stop, phone startup, context loss, interleaved geometry across frame boundaries, part fallback, and flat WASM memory across 3,000 `puppy_motion_tick()` frames and 10 start/stop cycles inside headless Chromium.

