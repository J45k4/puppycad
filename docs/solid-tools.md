# Native solid tools

PuppyCAD uses the Flexscript `cad` library for these features. A project stores
the recipe and the original source features. Editing the sketch rebuilds the
result. The editor can open, render and export these projects. Author the
operations through the CLI, `cad_apply` or Flexscript.

Native builds can [run supported geometry batches on the GPU](hybrid-compute.md).
The project recipe, geometry limits and export format stay the same.

Open the [solid tools example](../examples/solid-tools.pcad.ir) with
`./run.sh examples/solid-tools.pcad.ir`. Use F6 to inspect the individual
parts. The assembly contains a blue gyroid sheet, a teal guide with an
orange dovetail key, a twisted bar and a bent strip. The guide sweeps a
1 mm slice of the key through a box with 0.25 mm extra room on either
side. A Minkowski sum constructs the cutter, which is subtracted from the
guide blank. Its construction history is in the first part.

Run the joint check from the PuppyCAD checkout after building.

```sh
workdir/flexscript/puppycad --project examples/solid-tools.pcad.ir query --mrc --sweep --samples 161
```

## Try a sliding clearance

From the PuppyCAD checkout, build once and make a temporary copy of a part.

```sh
./build.sh build
app=workdir/flexscript/puppycad
dir=$(mktemp -d)
cp tests/fixtures/extruded-rectangle.pcad "$dir/plug.pcad"
"$app" --project "$dir/plug.pcad" apply '[
  {"op":"solid_tool","kind":"clearance","margin":0.25,"name":"Running clearance"},
  {"op":"solid_tool","kind":"simplify","tolerance":0.001}
]'
"$app" --export "$dir/plug.pcad" "$dir/cutter.stl"
"$app" --project "$dir/plug.pcad" inspect
```

The 160 × 100 × 60 mm block produces a 160.5 × 100.5 × 60.5 mm cutter.
A positive margin adds material on each side along the three axes. For a
sliding part, enlarge a copy of the moving piece and subtract it from the
housing. To cover the whole stroke of a straight slide, use a box spanning the
stroke plus the desired clearance as the second body in a Minkowski sum.
Check the full travel once the housing and moving part are assembled.

## Authoring

`apply` accepts a JSON operation, an array, or a filename containing either.
Use the same operations in a live `cad_apply` batch. A failed operation
leaves the saved project unchanged. Distances in documents are **millimetres**.
An extrusion with `"endCondition":"blind"` also accepts `"startOffset":-2`
to start 2 mm behind the sketch along its local normal.

A native v4 feature has `"type":"solidTool"` and a `kind`. As with other
features, give it an ID and include it in the part's root and history order.
The authoring API supplies IDs and default operations.

* Generators create a `newBody` by default. They also support `join` and `cut`.
* Modifiers use `"operation":"modify"`. They change the active body or the
  body created by `targetId`. Use the ID of the feature that created the
  body, even if subsequent operations changed its geometry. The CLI can also
  resolve feature names.
* Binary modifiers require a distinct `toolId`. They consume the tool body
  unless `"keepTool":true`. Source features remain in history. A suppressed,
  consumed or missing body cannot be used as an operand.

```json
[
  {"op":"solid_tool","kind":"point-hull","name":"Travel box",
   "points":[[-1,-1,-1],[1,-1,-1],[-1,1,-1],[1,1,-1],
             [-1,-1,1],[1,-1,1],[-1,1,1],[1,1,1]]},
  {"op":"solid_tool","kind":"minkowski-sum","targetId":"extrude-1","toolId":"Travel box"}
]
```

### Available operations

| Kind | Inputs | Result |
| --- | --- | --- |
| `point-hull` | `points` as XYZ triples | Convex envelope of at least four noncoplanar points |
| `repair-mesh` | `vertices` as XYZ triples, flat zero-based `triangles`, optional `tolerance` | Weld coincident points, remove repeated facets and validate the resulting indexed surface. Positive tolerance also simplifies it. |
| `implicit` | `field` and parameters below | Triangulated isosurface |
| `cleanup` | Current body | Weld and deduplicate, then validate |
| `simplify` | `tolerance` ≥ 0 | Collapse suitable edges while checking the local surface error, link and orientation |
| `hull` / `hull-pair` | One / two bodies | Convex envelope, including any gap between bodies |
| `clearance` | Signed `margin` | Grow or shrink with an axis-aligned cube of half-width `abs(margin)` |
| `minkowski-sum` | Two bodies | All sums of a point in the target and a point in the tool |
| `minkowski-difference` | Two bodies | All translations that place the entire tool inside the target |
| `union` / `subtract` / `intersect` | Two bodies | Boolean combination of existing bodies |
| `refine` | `maxEdge` | Split long edges and share new vertices across neighbouring triangles |
| `warp` | `vertices` | Replace the indexed vertex positions in order, preserving connectivity |
| `twist` | `degrees` and `tolerance` | Rotate about the vertical centre line, starting at the bottom and increasing along Z |
| `bend` | `degrees` and `tolerance` | Curve the X span in the XZ plane around the mid-thickness surface |

Twist and bend adaptively split edges using transformed midpoint deviation.
Angles accept increments of 0.001°. Twist allows up to four turns. Bend must
be less than one turn and leave room for the thickness of the part.
Twist and bend cache the signed angle of each vertex for one subdivision
round. An edge spanning more than 90° needs a split even if its mapped
midpoint falls on the chord. When no edge needs splitting, refine,
twist and bend reuse the existing triangles. Twist and bend still update
vertex positions. The same topology and volume checks run after each
operation.

For a custom deformation, use `cad_surface_points` and `cad_warp` in Flexscript
to compute new XYZ positions. Recompute the map if changes to earlier
features alter vertex count or order.

### Implicit fields

```json
{"op":"solid_tool","kind":"implicit","field":"gyroid",
 "size":[20,20,20],"period":20,"band":0.65,"cells":10}
```

* `gyroid` samples a finite sheet over a box. `period` is the wavelength in
  millimetres. `band` is a dimensionless threshold between 0 and 1.5.
  Wall thickness depends on the field gradient and sample resolution.
* `gyroid_clipped` uses the same dimensions and band. It samples both
  isovalues independently, then closes the sheet directly on the six box
  faces. An edge crossing both walls gets two intersections. Use 4–64
  intervals on each axis with at least eight per period, so the largest
  size divided by `cells` must be at most `period / 8`. The original
  `gyroid` keeps its half-cell padding for existing projects.
* `sphere` takes `radius`, optional `center` and `cells`.
* `grid` takes XYZ bounds `min` and `max`, cell counts `nx`, `ny`, `nz`,
  and `values` with exactly `(nx+1)(ny+1)(nz+1)` integers, X varying
  fastest, then Y, then Z. Values below `level` (default zero) are inside.
  Keep all boundary samples outside. Samples and level are limited to ±10¹².

The grid supports 1–64 cells per axis. The built-in sphere needs at least
three and the gyroid at least four. Start with a low count. Grid size,
triangle count, geometry work and time are separate limits.

For example, the following sheet fits the default preview budget. It
generates 6,360 triangles across three components. Check for detached
corners before using a clipped sheet as one printed part.

```json
{"op":"solid_tool","kind":"implicit","field":"gyroid_clipped",
 "size":[20,20,20],"period":20,"band":0.15,"cells":10}
```

For the original 20 mm gyroid above, 10 and 12 cells gave one closed body with
4,560 and 7,440 triangles respectively. At 6 or 8 cells the surface split
into two components. Check connectivity again after changing the size,
period, band or resolution.

## Validation and limits

The default standalone budget is 10,000 triangles, 16,000 vertices,
2,000,000 work units and a 1.5 second deadline. Assembly evaluation uses
larger limits. The kernel uses integer nanometres and a 0.0001 mm weld
tolerance. Nonconvex offsets decompose solids into convex cells and can cost
substantially more than a Boolean cut.

A repair may reject an open shell or ambiguous junction. It does not infer
missing walls. Cleanup checks that the triangles around each vertex
form a single oriented cycle. This checks both edge pairing and vertex
connectivity. STL export repeats the check for each part using its
actual float32 coordinates. Both checks reject collinear edges with
overlapping interiors, even when their endpoints differ. Segments may
meet at an endpoint.
After pairing edges, the validator walks the triangles in face order and
checks each edge once. Evenly spaced segments on the same line use a pair
of bitsets. Irregular spacing or a span beyond the bitsets switches that
line to an interval tree, preserving all earlier segments.
These checks do not detect every possible self-intersection. The binary
STL buffer must be smaller than 16 MiB.
Export larger assemblies in parts. Simplification
tolerance bounds a local plane test. Verify important dimensions and
clearances after simplification, warping or sampling.

## Library and tests

The reusable implementation lives in Flexscript's `libs/cad`. Use
`cad_project_add_solid_tool(project,config)` for a v4 project. It returns a
modified copy or zero with `cg_error` set. `cad_project_add_extrusion_at`
accepts a final signed offset in nanometres.

Edit the geometry and its unit tests in the
[shared SDK](flexscript-native.md#build-and-run). The following commands
exercise that SDK directly and then test the PuppyCAD integrations.

```sh
sdk=$(./build.sh sdk)
FLEXSCRIPT_LIB="$sdk/libs" "$sdk/flexscript" run --restricted --jit --fuel=500000000 --memory=256m --timeout-ms=120000 "$sdk/libs/cad/tests/solid-tools.flex"
./build.sh test tests/solid_tools.flex tests/solid_tools_live.flex -v
```

The live test edits a private copy through MCP, checks an exported STL,
rejects an invalid batch and verifies that one undo restores both edits.
