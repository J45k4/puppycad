# Slicer simulation and printability checks

Use **Slice** in the toolbar or **Ctrl+Shift+P** with a solid open. Right-click a
part in the design tree or an occurrence in the viewport and choose **Slice part**
to put that part in its own local orientation on the bed. The name at the top
opens a list of parts. Selecting one here leaves the drawing's active item,
placement, camera and undo history intact.

An assembly preview shows the bodies in their assembled positions. A single
part is usually a better way to check a print. The preview does not arrange
the bodies, merge overlaps or multiply a selected part by its instance count.
A single part can contain multiple bodies.

## Try it

Run from the PuppyCAD checkout. The sample has a side boss starting on
layer 26 and a pocket higher up.

```sh
flexscript build
cad=workdir/flexscript/puppycad
model=tests/fixtures/face-sketch.pcad
"$cad" --slicer "$model" --supports --layer 24
"$cad" --project "$model" slice --supports --bed-only --layer 24 --svg workdir/roof.svg --all-layers
"$cad" --project "$model" slice --layer 80 --svg workdir/pocket.svg --all-layers
"$cad" --project tests/fixtures/assembly.pcad slice --part Arm --orientation -y
"$cad" --project tests/fixtures/assembly.pcad slice --all-parts --all-layers
```

| Control | Effect |
| --- | --- |
| **Play** or Space | Start or pause layer playback. Playing from the top restarts at the bed. |
| Slider, arrows, Page Up / Down | Scrub, step one layer or step ten layers. Home and End go to the first and last layer. |
| **3D**, **Layer** or L | Switch between the build so far and the current layer viewed from above. |
| Drag, middle drag, wheel | Orbit in 3D, pan, or zoom at the pointer. In Layer view a left drag also pans. **Fit** or F resets the view. |
| **Build direction** | Choose the source axis pointing up. For example, −Y puts the positive Y face down. |
| **Overhangs**, **Layer →** | Toggle red highlights or jump to the first affected layer. Check both bridges and unsupported islands. |
| **Supports** or S | Choose **Off**, **Bed only** or **Everywhere**. S turns supports off, or enables **Everywhere** when off. |
| **Roof →** | Jump to the first support roof. Step forward to check the gap and the first layer of the overhang. |
| **Analyze all layers** | On Generic FDM, calculate total path length and approximate filament use, including a separate support estimate. An empty layer can be inspected directly. |
| **Exit** or Escape | Close a popup or return to the design. |

Scroll over the settings panel to reach additional rows on short windows.
On narrow windows, open **Settings** from the top bar. The live `status`
response includes a `slicer` object while the preview is active. Editing through
the live connection is suspended until exit.

## Simulation

Both profiles use a 0.4 mm nozzle and 0.42 mm lines. The defaults are 0.2 mm
layers, two walls and 15% alternating rectilinear infill.

| `--printer` | Build volume in mm | Accepted layer height in mm |
| --- | --- | --- |
| `generic` (default) | 220 × 220 × 250 | 0.08–0.32 |
| `k1-max` | 300 × 300 × 300 | 0.08–0.30 |

The geometric preview works without an external slicer. PuppyCAD evaluates the
closed solid with its manufacturing tessellation, rotates it onto the selected
axis and places its lowest point at Z = 0. A plane through each layer's
midpoint intersects the triangles. Linked crossings give the perimeters and
holes. Walls are inset by half a line width, then by a full width per wall.
Infill is clipped against these boundaries. Dense skin covers three layers
near top and bottom faces, including internal steps and recesses. Mint and
blue show outer and inner walls, amber shows infill and violet shows skin.

Bed contact sums projected areas of flat, downward faces on the bed.
Overhangs flag downward faces above the bed less than 45° from horizontal.
The red overlay is clipped to the selected layer. This heuristic includes
bridges that may print successfully and can miss problems such as weak
adhesion, thin details, warping or poor tolerances. The simulation treats
bodies separately for model paths, models rectangular tracks and omits tool
travel, purging and brims. Use the approximate filament figure for comparisons.
Playback advances one layer per step, independently of machine time.

### Repeated layer cuts

For a single body of up to 32,768 triangles and 65,536 vertices, PuppyCAD
tries to index the placed mesh once. Each descending edge needs an
oppositely directed mate. The index keeps adjacency and possible loop
starts by height. A face with an earlier incoming neighbour in the
same loop cannot be its first face. The index checks neighbours in
both directions and preserves the ordinary cutter's loop order.
On vertical walls it can skip a run of collinear segments when
the same segments would be removed by the ordinary cutter throughout
the height interval. At each requested height the scan computes the
remaining intersections, closes the loops and measures their signed
areas. The index does not store finished contours.

The interactive scan batches up to eight layers and the CLI up to 64.
Native CPU workers can trace separate layers in parallel. The ordinary
cutter handles multiple bodies, unsupported topology and stacks that
exceed the index capacity. Both paths feed the same walls, skin, infill
and support calculations. A benchmark of just the outlines excludes
those later steps and cannot predict printer time.

### Inspect supports

On the side-boss example, choose **Everywhere**, then **Roof 24** and **Layer**.
The pale pink lines on layers 23 and 24 form a dense roof under the boss.
Layer 25 leaves an air gap beneath it. On layer 26 the boss begins. Step back
to layer 4 to see the sparser pink ribs. Turn supports off to compare the
same layer without losing your view.

| Placement | What the simulator generates |
| --- | --- |
| **Off** | Model paths only. This is the default. |
| **Bed only** | Straight supports with a vertical route to the build plate. An overhang above another shelf can remain unsupported. |
| **Everywhere** | Bed supports plus supports that start above a lower face of the part. Check that you can remove them from recesses. |

PuppyCAD samples vertical columns one line width apart through the oriented
solid. It combines touching or overlapping material before looking for air
below a flagged face. It checks adjacent columns for clearance, leaves one
full layer of separation from the model above and below, and fills the
remaining space with alternating ribs. Their normal spacing is five line
widths (2.1 mm), with extra strokes along exposed boundaries. The first
layer is dense. The last two layers form a roof wherever there is room.
Supports starting on the model also get a dense lower interface.

The 3D view shows earlier support paths as translucent lines. For very
large jobs it samples earlier layers to keep navigation responsive. **Layer**
shows the selected layer at full line width, as does SVG export. The
simulation can miss narrow features between samples. It does not generate
tree supports, decide whether a bridge will span a gap, or predict removal
forces. Red overhangs always describe the original part. They remain visible
with supports enabled so you can check coverage.

## CLI options and report

Use `--slicer FILE` for the interactive view or `--project FILE slice` for a
headless JSON report. Both take the following options.

- `--part NAME_OR_ID` selects a project part. Use its ID when names repeat.
- `--orientation z|-z|y|-y|x|-x` sets the upward source axis, default `z`.
- `--printer generic|k1-max` selects the local machine limits.
- `--layer-height MM` accepts a decimal value between 0.04 and 1 mm in
  0.001 mm increments. The selected profile limits are checked separately.
- `--walls 1..6` and `--infill 0..100` set wall count and fill percentage.
- `--layer N` is one-based. The window opens at the top by default. The
  report samples the middle layer by default. The final layer can be shorter.
- `--supports` generates supports everywhere in the simulation. Add
  `--bed-only` to restrict them to the plate. The same choice is passed to
  Creality Print if you request a machine check.
- `--gyroid` selects gyroid infill for the Creality check. The default is
  the pattern in the saved process. The geometric preview stays rectilinear.
- `--filament PRESET` selects an installed Creality Print filament profile
  for this check only. Pass the full preset name in quotes, without a file
  extension. Omitting it uses the saved filament. In headless mode this
  option requires `--check-creality`.

The headless command also accepts `--svg OUT.svg` for a single top-down
path drawing, `--all-layers` for a full simulation and `--check-creality`
for the optional machine check. In headless mode `--gyroid` and `--filament`
require `--check-creality`. A support preview works without Creality Print.

Read `status`, `warnings` and `errors` together. A status of `clear` means
the checks found no issues. A status of `review` means the calculation ran
and some features need inspection. Both return exit code 0 and `ok: true`.
A status of `blocked` returns exit code 1 and `ok: false`, for example when
a model exceeds the build volume, a layer height is outside the profile or
the requested slicer check fails. Invalid arguments and geometry errors
exit with a diagnostic on stderr. A successful slice cannot establish that
a physical print will succeed.

Use `--all-parts` on a project to check each part definition in document
order, including parts inside folders. This checks unplaced parts too. Repeated
assembly instances count once. The result has a `parts` array and `counts` for
each status. A failed part is marked `blocked` and the remaining parts still
run. The command exits with code 1 if any part is blocked. Batch mode uses
the same orientation and process for every part. Omit `--part`, `--layer`
and `--svg` in this mode. Adding `--check-creality` requests a separate
offline slice of each eligible part.

The `layer` object contains top and sample heights, cross-sectional area,
contour and hole counts, segment count and path length by role. With
`--all-layers` on a model within the machine limits, `build` also contains
empty-layer counts, integrated section volume, estimated extrusion volume,
total path length and filament length at 1.75 mm diameter. Volumes are in mm³
and lengths in mm. Check `firstEmptyLayer` for small features that disappear
or gaps between bodies. The `crealityPrint` object, when requested, is a
separate result from the actual slicer.

The `support` object records `mode` and `generated`. When supports fit, it
includes `firstLayer`, `lastLayer` and `firstRoofLayer`. The footprint
estimates the area of support cells on the bed. `onModel` identifies supports
starting above another face. `skippedOnModel` flags placements excluded by
**Bed only**. With supports enabled, `layer.pathLengthMm` and SVG classes
distinguish `support` from `supportInterface`.

The `build` totals include supports once. The support contribution is also
reported as `supportLayers`, `supportPathLengthMm`, `supportVolumeMm3` and
`supportFilamentMm`. Section area, solid volume and part contact area still
describe only the model.

### Reading a printability check

| Result | What to check next |
| --- | --- |
| **Geometry check** shows **Review** and Creality Print reports no warnings | The red overlay describes the original solid. Check `crealityPrint.supportPaths` to see whether the slicer added supports, then inspect whether you can remove them from pockets and holes. |
| **No flat face on the bed** | The lowest feature might be an edge or a curved surface. Compare the flat contact area in other build directions, even if the machine check succeeds. |
| An empty simulated layer or a rejected thin part | Check the first affected layer in **Layer** view. Real slicers may handle narrow features differently from the fixed-width simulation. |
| A material mismatch | Check the filament type in the result. Select a matching installed preset or use `--filament` to test it without changing the saved profile. |

## Creality Print on Linux

The first adapter targets the **Creality K1 Max with a 0.4 mm nozzle**.
Select that machine, a matching process and one filament in the Creality Print
Flatpak (`io.github.crealityofficial.CrealityPrint`). The native build copies
the optional Python 3 helper beside the executable. The helper uses standard
library modules and requires `/usr/bin/python3` and `/usr/bin/flatpak`.

Choose **K1 Max** and **Check in Creality Print**. Change support placement or switch
the infill pattern from **Saved** to **Gyroid** and run the check again to
compare. Changing a part, direction or process setting clears the previous
result. You can scrub the preview while a check runs.
The browser version can simulate the two profiles. Running the local Flatpak
requires the native app.

When a part specifies PLA, PETG, ABS, ASA or TPU, the window offers a
matching **Generic** preset beside **Saved**. Confirm that the preset exists
in your installation. PuppyCAD reports a missing or incompatible preset
instead of substituting another one. If the reported filament type differs
from the design material, the preview and JSON warnings flag that difference.

```sh
cad=workdir/flexscript/puppycad
model=tests/fixtures/face-sketch.pcad
"$cad" --project "$model" slice --printer k1-max --check-creality
"$cad" --project "$model" slice --printer k1-max --check-creality --supports
"$cad" --project "$model" slice --check-creality --supports --bed-only
"$cad" --project "$model" slice --check-creality --filament 'Generic PLA @Creality K1 Max 0.4 nozzle'
"$cad" --project "$model" slice --check-creality --supports --gyroid --infill 30 --walls 4 \
  --filament 'CR-PLA Matte @Creality K1 Max 0.4 nozzle'
```

The check reads the latest saved Creality Print configuration under the
Flatpak's config directory and resolves inherited machine, process and filament
presets. It checks the nozzle, bed and layer limits, then overrides layer
height (including the first layer), wall count, sparse fill percentage and
normal automatic support placement in temporary copies. It changes the fill pattern only
when requested. Speeds, temperatures and brim settings come from the presets.

PuppyCAD passes a placed STL and the copied settings to the slicer's offline
CLI with networking disabled. It reads the slice report and checks generated
G-code metadata against the requested settings. The result includes preset
names, material, infill pattern, print time estimate, filament weight,
layer count and any warning. `crealityPrint.supportMode` reports the verified
setting. `crealityPrint.supportPaths` says whether the slicer actually
produced support moves. Creality Print calculates its own supports and can
use different layer counts. The viewport continues to show the geometric
simulation. Temporary files are removed after the
check. No print is sent and the drawing and saved presets stay unchanged.

To exercise the local integration in addition to the geometry and window tests,
run the following with one K1 Max filament selected and the Generic PLA preset
installed.

```sh
PUPPYCAD_TEST_CREALITY=1 flexscript test tests/slicer.flex tests/window/slicer.flex -v
```
