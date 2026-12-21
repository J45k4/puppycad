# Mechanical checks

Use **MRC** to check how the parts fit in the saved pose. Turn on **Sweep
Joints** to exercise each moving joint. **Cols** lists mesh penetrations.
**Gaps** shows pairs that fall short of the clearance or tolerance allowance.
Select a row to see the parts, pose and measured gap. Edit the global
clearance, tolerance and joint requirements in **Rules**.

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

After `./build.sh build`, try the bundled arm or substitute an assembly file.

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
| `toolAccess` | Name a bolted `connection`, choose `side` (`a` or `b`), and specify `diameterMm` and `lengthMm`. The cylinder starts at each hole along the interface axis. Optional `reverse: true` reverses the direction before applying a signed axial `offsetMm`. |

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
  additional adaptive probes, which can be different for every pair.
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
