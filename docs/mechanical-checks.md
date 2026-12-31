# Mechanical checks

Use **MRC** to check how the parts fit in the saved pose. Turn on **Sweep
Joints** to exercise each moving joint. **Cols** lists mesh penetrations.
**Gaps** shows pairs that fall short of the clearance or tolerance allowance.
Select a row to see the parts, pose and measured gap. Edit the global
clearance, tolerance and joint requirements in **Rules**.

**Motor** opens a separate [motor analysis report](motor-analysis.md) in MRC.
This view reads the active assembly and can reuse named bearing fits and
assembly paths. Refresh it after editing a companion profile. The ordinary
joint sweep and clearance settings remain independent of the report.

To jump to a finding from an agent, use `open_mrc` in `cad_apply`. With
`filter: "gaps"`, `select` accepts a zero-based row index, a check ID or
the displayed pair of names. For example, this opens a gap found by a
joint sweep on OpenCar.

```json
[{"op":"open_mrc","filter":"gaps","sweep_joints":true,"select":"RearDoor_Left / RearQuarter_Left"}]
```

Use **Motion → Collide** to see an animation on a timeline. A red interval
can mean a collision or an incomplete check. A yellow interval indicates
an issue or a measured gap under the panel's 2 mm warning threshold. Read
the MRC result for the project's actual acceptance threshold.

## Run a check

After `flexscript build`, try the bundled arm or substitute an assembly file.

```sh
cad=workdir/flexscript/puppycad
"$cad" --project tests/fixtures/assembly.pcad query --mrc --sweep --samples 5
"$cad" --validate-requirements examples/opencar-geometry.requirements.json
```

With the powered-window OpenCar assembly selected, use these commands.

```sh
"$cad" --project OpenCar-power-windows.pcad query --mrc --require-joint-specs \
    --sweep --animation PowerWindows --samples 5
"$cad" --project OpenCar-power-windows.pcad measure FrontDoorGlass_Left FrontDoor_Left
"$cad" --project OpenCar-power-windows.pcad measure --mesh
"$cad" --project OpenCar-power-windows.pcad measure --animation PowerWindows --samples 5
"$cad" --project OpenCar-power-windows.pcad check-requirements examples/opencar-geometry.requirements.json
```

For unsaved edits, replace `--project FILE` with `--live`. In MCP use
`cad_query` with `include_mrc`, `require_joint_specs`, `sweep_joints`,
`animation` and `samples` as needed. Use `cad_measure` with `a`, `b` and
`clearance: true` for one pair, `mesh: true` for a scene scan or `animation`
and `samples` for a clip. The pair measurement returns `minClearanceMm` and
`meshOverlapping` for the solids. The older `minGapMm` and `overlapping`
fields measure the axis-aligned bounding boxes, which can overlap even when
the surfaces are separated.

A successful query can return `mrc.status: "failed"`. For an automated edit
loop use [pinned product requirements](product-requirements.md). The
`check-requirements` command exits with 0 for a pass, 1 for an unmet rule
and 2 for invalid input. All checks use temporary poses and leave the
saved model alone.

If the mesh or pose list is incomplete, the checker returns
`missing_geometry` and zero checked pairs and connections. No fit or
collision result is available for that run. Fix the assembly evaluation
error before adjusting hole positions. For large assemblies, building the
collision index has a separate time budget from listing the occurrences.

## Set the design rules

A `set_mech_rules` operation saves settings in `mechanical.rules`. Supplying
`checks` replaces the saved list. Leave that field out to keep the list or
send an empty array to clear it. This example requires joint details, adds
0.1 mm of manufacturing allowance per part and checks a minimum ground gap.

```json
[
  {
    "op": "set_mech_rules",
    "minClearanceMm": 2,
    "toleranceMm": 0.1,
    "checkRevoluteJoints": true,
    "checkPrismaticJoints": true,
    "checks": [
      {
        "id": "tray.height",
        "type": "ground",
        "targets": ["BatterySkidTray_60kWh"],
        "groundZMm": 0,
        "minClearanceMm": 150
      }
    ]
  }
]
```

To hold criteria outside the editable model, use a version 1 `mechanical`
rule. The [OpenCar example](../examples/opencar-geometry.requirements.json)
includes all seven named check types. Its thresholds, tool dimensions,
access directions and assumed assembly order are illustrative. Replace
them with the design's agreed requirements.

- `minClearanceMm`, `toleranceMm` and `minCableConnections` can raise the
  corresponding saved limits. The checker uses the larger value for each.
- `requireJointSpecs: true` requires both rotating and sliding connections.
  The equivalent query option is `--require-joint-specs`. A positive
  `minCableConnections` also enables cable checks.
- `sweepJoints: true` runs each unlocked, unsuppressed revolute or prismatic
  joint through its limits. An unlimited revolute uses up to one full turn
  within its command range. An unbounded slider requires travel limits.
  `animation` names a kinematic clip and can be used together with
  `sweepJoints`. An explicit empty track list represents an idle hold.
- `samples` requests 2 to 4096 nominal positions per joint or clip. Defaults
  are 5 for joint sweeps and 8 for MRC clip sweeps. The separate
  `measure --animation` command defaults to 16 timeline buckets.
- `checkCables` enables cable validation with optional `minCableBendRadiusMm`
  (default `6.0 mm`), `cablePortSeatToleranceMm` (default `2.5 mm`),
  `maxCableGuideOffsetMm` (default `0`, disabled unless set or `anchored: true`
  on a guide), `strictCableSeating` (bool, default `false` — promotes detached
  ports and guides to errors), and `strictCableRouting` (bool, default `false`
  — promotes `cable_forced_wrap` to an error).
- `checks` adds named checks to the saved list. IDs must be unique across
  both lists. A misspelled field or an unresolved or ambiguous target fails
  the check. Use occurrence names or IDs, not part library names.

## What gets checked

### Mesh collision and clearance

MRC checks collision-enabled pairs. It first rejects distant bounding boxes,
then tests the triangles of the evaluated solids and containment. A gap of
zero can be a touching surface. A `mesh_collision` means the mesh overlap
test detected penetration. The reported `overlapBoxMm` and `overlapMm`
describe bounding-box overlap and cannot be used as penetration depths.

The edge crossing test accounts for rounding when a rigid transform
places mesh vertices on the integer nanometre grid. For example, a lamp
seated flush on a hatch can share a face with it at any angle. A crossing
counts only when the edge endpoints lie on opposite sides of the triangle
plane beyond the rounding uncertainty. This calculation uses the local
triangle and edge geometry. It leaves the requested clearance and tolerance
stack unchanged.

For rotation about a principal axis, the sweep can rule out contact
between a grooved race and a rolling element by checking their radial
profiles. At every angle, each point keeps its radius and its height
along the axis. Conservative bounds on sloping lines in that section
can prove separation even when the radial and axial ranges overlap. The
same argument works for two drives rotating about a common principal axis,
including counter-rotation.

On compact mechanisms with parallel Z axes, gears can share a motion
curve while turning about different pivots. For collision-only checks
PuppyCAD can bound their relative rotation in short intervals. The
projection of each moving triangle stays inside the convex hull of its
two endpoint projections enlarged by a bound on curvature and roundoff.
Only non-horizontal faces cut the interior of a horizontal slice.
Starting with separated solids, the slices cannot begin to overlap
without two such boundaries meeting. This test can prove separation or
defer to the general 3D search. Clearance checks keep the full distance
test. No additional pair exemptions are used.

A rolling element can also spin about a tilted axis while a cage carries
it in a circle. For small assemblies, PuppyCAD bounds all the vertices
by a sphere around the spin centre. Its orbit projects to a disk in the
radial section. If a separating line exists between that disk and each
triangle of a race, the pair stays clear for the full turn. The bound
includes the required gap, tolerance stack and outward rounding. An
unsupported axis, a large assembly or an inconclusive bound falls back
to the general mesh sweep. The reported probe count excludes pairs
proved separate by these bounds. This checks geometric separation only.
It cannot establish bearing loads, preload or rolling contact.

With the optional [local designs checkout](../README.md#local-designs),
check the moving bearing cutaway with the following command.

```sh
"$cad" --project designs/opencar/Bearing-Motion.pcad.ir query --mrc \
    --animation BearingMotion --samples 33
```

The global separation target is `minClearanceMm + 2 * toleranceMm`.
For a 2 mm minimum with 0.1 mm per part, a nominal 2.15 mm gap leaves
1.95 mm in the worst case and triggers `tolerance_clearance`. A nominal
gap under 2 mm triggers `insufficient_clearance`. Equality passes.
The allowance is a simple worst-case sum. It does not model geometric
dimensioning and tolerancing, compliance or thermal expansion.

A new mechanical spec defaults to 0.2 mm. Files with no declared minimum
retain collision-only behavior unless a requirement supplies a minimum.
A connection's `allowContact` permits seating while retaining collision
checks. It defaults on for `bolted`, `revolute_joint` and `prismatic_joint`
connections. Directly fastened parts touching at home also count as seated.
An explicit `allowContact: false` on their connection requests the gap check.
Parts connected by a rigid chain of fasten mates keep their home separation
through a rotation. Animating an attachment frame breaks that chain for the
clip, so the checker measures the changing gap.
Use `allowOverlap` only for intentional interference. It excludes the pair
from the ordinary scan. A pinned `mechanical` rule additionally requires all
instance pairs to be covered. Standalone `rotation` and `electricSlide`
requirements check moving geometry even for collision-disabled objects.

### Modeled screws and tap drills

A nominal screw overlaps the wall of an unthreaded tap drill in a simplified
model. Keep the two solids at their design diameters and describe the
engagement explicitly. Leave the existing `bolted` connection between the
clamped part and the receiving part in place. Add one `thread_engagement`
connection per modeled screw.

| Endpoint | Required geometry and interface |
| --- | --- |
| `a` | Screw with a single `bolt_pattern` seat, role `external_thread`. The origin is the underside of the head. The axis points toward the tip. Use the under-head length for `thicknessMm`. |
| `b` | Receiving `bolt_pattern`, role `thru` or `threaded`. The axis points out of the pilot. Provide the tap drill diameter in `holeDiameterMm` and usable thread depth in `thicknessMm`. Use a zero-based `holeIndex` for a multi-hole pattern. |

Both interfaces need the same metric `thread`, an in-plane `uAxis` and
explicit hole coordinates. For a centred hole use `[[0, 0]]`. An example
operation for an assembly with those interfaces already defined follows.

```json
{
  "op": "add_mech_connection",
  "name": "Hatch upper left",
  "kind": "thread_engagement",
  "a": {"instance": "Bolt_FrontHatch__BayMountTL_0", "interface": "ExternalThread"},
  "b": {"instance": "FrontHatchLugTL", "interface": "HatchTap", "holeIndex": 0},
  "withdrawalMm": 6.5
}
```

MRC checks the actual shoulder, shank diameter, length, alignment and
insertion depth. It tests a closed head and grip envelope up to the pilot
lip and a second gauge inside the tap drill to the screw tip. The core
gauge uses 98% of the declared diameter to fit a 16-sided bore. Four radial
probes at mid-engagement check for surrounding stock. Alignment and nominal
profile tolerances are 0.005 mm. An invalid pair reports
`invalid_thread_engagement` and still undergoes ordinary collision testing.
Other parts, including the clamped part, always keep their own checks.
Do not set `allowOverlap` on these connections.

Optional `withdrawalMm` extends the tested head envelope for service.
It must be positive and no longer than the shank. During a sweep the
verified contact applies only within that stroke, with coaxial rotation
and monotone axial travel. Other relative motions use the full solid test.
This models clearance and engagement envelopes. It does not evaluate
thread pitch, fit class, preload, stripping strength or tool access.

`query --mrc` reports `engagementMm` and `holeIndex` on passing connections.
`measure --mesh` preserves the raw `overlapCount`, splits it into
`threadContactCount` and `otherOverlapCount`, and lists other overlaps
first. A measured pair can have both `meshOverlapping: true` and a positive
`threadEngagementMm`. The latter identifies a verified thread contact.

### Joint and cable coverage

`jointCoverage` lists the total, specified count and missing mate names for
each joint type. A match needs a connection of the right kind between the
same two occurrences, with matching `mateId` when supplied. Specify the ID
to distinguish multiple joints between the same parts. The separate
connection diagnostics still apply to a matched joint. For example, a
`prismatic_joint` needs guide interfaces aligned with the slider's travel
axis and within the transverse alignment tolerance.

Coverage is informational until requested. A missing physical joint then
produces `unspecified_revolute_joint` or `unspecified_prismatic_joint`.
`cableConnections` counts declared mechanical cables in the assembly.
A BOM wiring link alone cannot satisfy that count.

### Cable routing and validation

With `checkCables: true`, flex cable geometry is checked both at home and
across requested joint/animation sweeps:

- `cable_collision` checks the main body (`[2.5 .. total-2.5 mm]`) against all
  non-exempt solids and checks each end stub (`[0.5 .. 2.5 mm]`) against all
  non-exempt solids except that port's own body so close neighbor bodies near a
  port are caught. Each tested span uses a closed mesh with shared rings at
  bends and end caps. This lets the solid containment check detect a small
  part inside the jacket without mistaking a clear part inside the arc of
  the cable for a collision. As with other faceted geometry, the test
  approximates the round jacket and the path between curve samples.
- `cable_port_buried` (error) flags a `cable_port` whose exit probes (`+0.35 mm`
  and `+1.5 mm` along its axis) stay inside its owner body or whose origin/exit
  lies inside a neighbor body. `cable_port_detached` (warning, or error with
  `strictCableSeating: true`) flags a port farther than
  `cablePortSeatToleranceMm` (default `2.5 mm`) from its owner surface.
- `cable_guide_missing_instance` (error) flags an unresolved guide `instanceId`.
  `cable_guide_buried` (error) flags a guide point inside solid geometry.
  `cable_guide_detached` (warning, or error with `strictCableSeating: true`)
  checks surface distance whenever the guide sets `maxOffsetMm > 0`, the rules
  set `maxCableGuideOffsetMm > 0`, or the guide sets `anchored: true` (default
  `8.0 mm`). Legacy unanchored guides without an offset rule stay allowed.
- `cable_forced_wrap` (warning, or error with `strictCableRouting: true`) flags
  a nominal cable route whose interior relied on PBD push-out wrapping around
  solids (curve stats flag bit `8`).

To generate clean routes automatically, run the pure-Flexscript 3D cable
autorouter via `auto_route_cables` (`cad_apply` / `--project FILE apply` /
`--live apply` / MCP) or the standalone CLI:

```sh
"$cad" --project assembly.pcad route-cables \
    '{"fixBadPorts":true,"clearanceMm":2.0,"minSlackMm":10.0,"autoLength":true}' --save
```

The spec accepts stdin (`-`), inline JSON, or a file path, plus optional
`save: true`. Supported keys are `assembly`, `cables`, `snapPorts`,
`fixBadPorts` (default `true`), `clearanceMm`, `minSlackMm`, `maxGuides`
(`1..8`), `anchorToSurface`, `maxGuideOffsetMm`, `animations`, `sweepSamples`
(`3..33`), `autoLength` (default `true`), and `preserveExisting`. When `autoLength` is enabled, `lengthMm` is sized from `max(worstTautMm + minSlackMm,
worstArcMm)` rounded up to `0.5 mm` (preserving existing longer `lengthMm` or
`maxLengthMm` values when valid), with a post-sizing swept-pose fallback if
adding slack pushes a curve back into a solid. `fixBadPorts` repairs error-level
buried ports (preferring neighbor-clear exposed faces aligned toward the partner
port) without disturbing warning-only offset ports (pass `snapPorts: true` to
also snap detached ports), and `auto_route_cables` rolls back per cable if a
candidate route would worsen defect counts.

#### Shepherd full assembly

The optional Shepherd visualization generator creates cable ports in each
owner's local coordinates. For the generated leads it casts a short ray
through each mounting face and rejects an exit that misses the face by more
than 0.01 mm along its axis or points into the solid. The saved project also
enables strict routing and seating with a 0.3 mm maximum seat tolerance.
These settings belong to this assembly. The global defaults stay unchanged.

With the [local designs checkout](../README.md#local-designs), use the
Python environment from `designs/shepherd/requirements.txt`. A separate
output path keeps the current full assembly available during a rebuild.

```sh
study="$PWD/workdir/shepherd-150/harness-review"
py="$PWD/workdir/shepherd-150/.venv/bin/python"
"$py" tools/make_shepherd_full_viz_pcad.py --out "$study/Shepherd-150-Full-Viz.pcad"
"$cad" --project "$study/Shepherd-150-Full-Viz.pcad" query --mrc --require-joint-specs --bom-usage > "$study/mrc.json"
"$cad" --project "$study/Shepherd-150-Full-Viz.pcad" measure --mesh > "$study/mesh.json"
SHEPHERD_BUILD="$study" PUPPYCAD_BIN="$PWD/workdir/flexscript/puppycad" \
    "$py" designs/shepherd/wrist/harness_check.py --base-only "$study/Shepherd-150-Full-Viz.pcad"
```

The [mount generator](../tools/shepherd_fasteners.py) cuts the head seats,
board posts, hatch and lug pilots in the installed screw frames. It registers
each nominal shank with one pilot. The four service screws follow the
`GPUExchange` clip, backing out before the hatch moves. The finger pivots
retain their joint specifications and the passive ankle joints use their
saved poses and tracks.

`HandDemo` retimes every solved Optimal-12 pose for both hands. The finger
rods follow curved paths. Dropping alternate samples lets a rod cut through
a finger between otherwise clear poses, for example at 1,275 ms during
closure. Rebuild the base and any derived wrist assemblies after changing
the motion tracks. Check the moving assembly with `--animation HandDemo
--samples 5` in addition to the static MRC.

Inspect every cable connection's status and the issue list in the full MRC.
The motion fixtures in `base-cables.json` recheck flexible leads against the
posed parts. They omit unrelated assembly mates and supports. Use the full
MRC for those checks and the two rigid head harnesses. The
[wrist study](../designs/shepherd/wrist/README.md) also checks the replacement
arms and the complete installed harness. Identical errors in both source and
derived projects can disappear from a comparison, so the installed cable
checks must pass independently.

The parallel-wrist assembly adds [physical cable holders](../designs/shepherd/wrist/HOLDERS.md)
when `integrate.py` installs the replacement arms. Each fixed cable guide
uses the local coordinates of a mounted clip. The free bends at the elbow
and knee accommodate movement. In the wrist directory, run
`"$py" -m unittest -v test_holders` to check the attachment faces, channel
openings and installation access. After rebuilding the viewer, run
`"$py" holder_check.py` to check jacket clearance
against the clips, pads, surrounding hardware and sliding service tray.
These checks use nominal dimensions. They cannot establish snap force,
adhesive strength or fatigue life.

### Named checks

Each entry needs `id` and `type`. Lengths are in millimetres. Directions
and offsets use world coordinates unless a mounting axis is specified.

| Type | Inputs and interpretation |
| --- | --- |
| `motion` | Give at least two `drives`, each with `mate`, `from` and `to` in degrees for hinges or millimetres for sliders. All drives move linearly over the same progress from 0 to 1. One may stay fixed. Optional `samples` defaults to 5. Use multiple checks or a clip for other relative timings. |
| `clearance` | Check `a` and `b` against `minClearanceMm` plus optional `toleranceAMm` and `toleranceBMm`. This is an additional pair-specific limit, including on seated or hidden parts. It cannot lower the global requirement. |
| `pinch` | Check whether the gap between `a` and `b` reaches at least `minGapMm` and also closes below it. A crossing flags `pinch_risk`. Without a sweep that moves these parts relative to one another the result is `pinch_unverified`. This screens for possible closing gaps. It cannot establish accessibility to a person, closing force or sensor behavior. |
| `ground` | Check the lowest world Z of `targets` above `groundZMm` (default 0) against `minClearanceMm`. Omit `targets` to include all solids and use `exclude` to omit the tires. Include suspension or body movement in a sweep to check dynamic ground clearance. |
| `insertion` | Move `target` from its installed pose plus `offsetMm: [x,y,z]` to the installed pose. Include `movesWith` for companions and `exclude` for parts installed later. |
| `removal` | Move from the installed pose to the offset. Use `movesWith` for the service unit and `exclude` for parts already removed. |
| `assemblyPath` | Search for a straight insertion of `target` along the specified world `axis`. PuppyCAD computes the stroke and checks both directions by default. |
| `bearingFit` | Measure coaxial lands and compare the worst-case diametral clearances with the requested intervals. |
| `toolAccess` | Name a `bolted` or `thread_engagement` connection in `connection`, choose `side` (`a` or `b`), and specify `diameterMm` and `lengthMm`. Check each hole on a bolted pattern, or only the screw seat or selected pilot on a threaded connection. Optional `reverse: true` reverses the interface axis before applying a signed axial `offsetMm`. |

Clearance, pinch and ground checks share the saved pose and all requested
motion paths. Insertion, removal and tool checks start from the saved model.
Access paths test both endpoints and their intervening travel against the
other solids, including those with collision disabled. Optional
`minClearanceMm` on an access path defaults to zero to allow seated parts.
An obstruction identifies the blocking part and progress along the requested
direction. A blocked tool includes the zero-based `holeIndex` and origin.
A blocked path leaves alternative assembly sequences open.
The tool cylinder represents axial access for a socket or driver.
It does not cover a wrench swing or hand clearance.
The optional `against` list limits a tool check to parts already present
at that assembly stage. Omit it for access to a fully assembled project.

### Axial assembly and bearing fits

A gear train may rotate freely while its bearing cannot get past either
shoulder during assembly. Check the stage just before fitting the retainer.
The following example uses a selected bearing sample in a 50 × 66 × 8 mm
seat. The dimensions are example drawing limits in millimetres.

```json
[
  {
    "id": "install",
    "type": "assemblyPath",
    "axis": "z",
    "target": "CrossRoller",
    "against": ["Carrier", "Nose"]
  },
  {
    "id": "fit",
    "type": "bearingFit",
    "axis": "z",
    "centerMm": [0, 0, 46.8],
    "widthMm": 8,
    "bearing": "CrossRoller",
    "shaft": "Carrier",
    "housing": "Nose",
    "boreMm": [49.996, 50],
    "outsideMm": [65.995, 66],
    "shaftMm": [49.980, 49.991],
    "housingMm": [66.005, 66.025],
    "innerClearanceMm": [0.003, 0.023],
    "outerClearanceMm": [0.005, 0.030],
    "stops": [
      {"part": "Carrier", "side": "negative", "radiusMm": 26, "maxGapMm": 0.001},
      {"part": "InnerClamp", "side": "positive", "radiusMm": 26, "maxGapMm": 0.001},
      {"part": "Nose", "side": "negative", "radiusMm": 32, "maxGapMm": 0.001},
      {"part": "Collar", "side": "positive", "radiusMm": 32, "maxGapMm": 0.001}
    ]
  }
]
```

Both checks accept assembly axes `x`, `y` or `z`. For `assemblyPath`,
omit `against` to include every other solid or list the parts already in
place. Add companions to `movesWith` for a preassembled unit such as a
planet and its sleeve. The solver uses one stroke for the whole unit and
tests each moving part against every stationary part. Use `side` to
require `positive` or `negative`. With `either` (the
default), one clear path suffices. Each offset clears the projected bounds
by the requested `minClearanceMm` plus 1 mm. Look under each direction for
the offset, status and blockers. The first clear side is reported as
`approach`. An inconclusive path cannot pass on its own. The result covers
one rigid insertion at a time. Use explicit waypoints for a bent path.

For `bearingFit`, supply the bearing centre in assembly coordinates. The
checker follows one closed contour around the axis at 10%, 50% and 90%
of the width. Corners must cover all 16 angular sectors and lie within
the requested diameter band. It measures the shaft OD, both bearing diameters and
the housing bore independently of mate metadata. Use fine, coaxial surfaces
with enough angular samples and a straight seat across those sections.
Centre and width must locate the bearing ends to 0.0002 mm in the model.
Insufficient coverage or dimensions outside their bands give `bearing_land`.

Optional `stops` check axial retention. Each entry selects one shoulder
and a radius on the flat bearing end. At 16 equally spaced angles the
checker looks for the nearest flat faces on that side of the centre
plane. A missing face, penetration or gap over `maxGapMm` gives
`bearing_stop`. Select a radius on the intended ring using the supplier
drawing. These samples check axial location only. They do not predict
clamp force or contact pressure.

All six intervals are inclusive. For each hole and journal, minimum
clearance equals the smallest hole minus the largest journal. Maximum
clearance uses the opposite extremes. Negative limits describe interference.
A stack outside the clearance interval gives `bearing_fit`. The two
intervals in the result come from the drawing limits, even when a mesh
dimension fails. The mesh checks are sampled. Real runout, finish,
preload, thermal growth and assembly forces need independent assessment.

### Paths with a change of direction

Insertion and removal accept an optional `waypointsMm` array of 1 to 32
intermediate XYZ triples. All points are absolute offsets from the installed
pose in assembly axes. Supply the intermediate points in travel order.
Consecutive points, including the endpoints, must differ. Each leg is a
straight translation with the same companions, excluded parts and minimum
clearance. The original single-leg check remains the default.

```json
{
  "id": "fit.FL.stub",
  "type": "insertion",
  "target": "BlankStub_FL",
  "offsetMm": [5, -160, 0],
  "waypointsMm": [[5, 0, 0]]
}
```

In this example the offset from the sensor boss is held while the stub
advances along Y. It then moves 5 mm along negative X to centre. An actual
build stage also identifies the parts installed later in `exclude`.

The result records `segmentsChecked` for a multi-leg route. `checkedPairs`
counts distinct moving and stationary pairs and `probes` covers all legs.
An obstruction reports the zero-based `segmentIndex` in travel order,
`segmentProgress` within that leg and `progress` across the route. Each
leg has the same share of overall progress. These fractions do not imply
an assembly speed. An unresolved segment fails the check.

## Interpreting a sweep

PuppyCAD solves the requested poses and inserts every keyframe, merging
duplicate millisecond times. It also searches the intervening translation
and rotation paths. The search uses the actual pivots, inherited motion of
parent parts, gear ratios and linear or smooth keyframe timing. For example,
a sliding pane follows the rotating door. A full-turn wheel is checked even
when its start and end poses coincide.

For a planar `four_bar` the search solves the moving pins at intermediate
crank angles. It checks that the selected branch stays closed and that the
rocker and input-relative coupler move monotonically. A single rotation
requirement can also drive the output rocker. In this case collision
evidence reports the angle of that rocker. For animations or simultaneous
drives, command the input crank or its driving gear. Leave the followers
unkeyed. This covers OpenCar's two synchronized cranks and tie rods.

The conservative bounds can reject real mechanisms. A toggle, reversal,
angle wrap, unsupported follower chain or insufficient bound produces
`sweep_unverified`. A smaller monotone sector can be useful for diagnosis.
Clear endpoints alone cannot prove the path between them.

- `sweepSamples` counts solved nominal poses including extra keys.
  `sweepIntervals` counts paths between anchors. `sweepProbes` counts
  additional adaptive probes and bounded planar intervals, which can be
  different for every pair.
- `issues` retains a witness per defect and pair. A gap finding does not
  suppress a later collision. Each named motion has independent witnesses
  tagged with `motionId`. Inspect `pose`, `betweenSamples` and the applicable
  `angleDeg`, `distanceMm`, `ms` or `progress` when present. A witness is
  a reproducible failing pose. It may occur after first contact.
- Named results appear in `checks`. The observed gaps are measurements at
  the inspected poses. The search can stop after establishing a violation,
  so the lowest observation may be above the true minimum.
- `sweepComplete: true` means that no requested path was left unresolved.
  Check `status` and the errors separately. A failed solve produces
  `sweep_failed`. Invalid commands, unsupported paths or exhausted search
  budgets produce `sweep_unverified` or `access_unverified`. An incomplete
  sweep must not be accepted as clear.

The search prunes intervals using mesh distance and upper bounds on vertex
travel. It subdivides uncertain intervals down to 0.025 mm of remaining
relative travel for overlap and 0.0005 mm for clearance. The collision
test uses a 0.05 mm overlap tolerance. A pair has a budget of 8,192
adaptive probes per interval. For two independent single-axis spins
where either shaft travels more than four turns, the checker divides
the original time interval into up to eight equal spans, one per four
turns rounded up. Each span gets the same budget. The checker preserves
the original easing and witness time and counts probes across all spans.
A failed or unresolved span still fails the check. Accuracy also depends on the tessellation
and pose solver. Small features and near-threshold events can be missed.
This is a numerical check of the specified trajectories. It does not
explore every combination of joint positions. Cable reach and bend checks
still use solved poses. Physics simulations need separate verification.
No result validates physical safety.
