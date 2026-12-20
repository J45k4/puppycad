# Product requirements

A requirement names the behavior the product must have. For example, a rear
door must swing open by 65° and return with the window and handle attached.
A drawing with a fixed door may have no mechanical errors. It will still fail
this requirement, even if its hinge or the whole door is missing.

Keep the criteria in a JSON file alongside the CAD project. The file can exist
before any geometry does. Agree on names for the assembly and its instances,
or use existing IDs. Every rule has a unique ID and is required. A description
can explain intent to an agent. The typed fields determine the result.

## Try it

Run from the repository root after `./build.sh build`. The arm fixture and
[its requirements](../examples/arm.requirements.json) are included.

```sh
cad=workdir/flexscript/puppycad
"$cad" --validate-requirements examples/arm.requirements.json
"$cad" --project tests/fixtures/assembly.pcad check-requirements examples/arm.requirements.json
```

Validation returns `status: "valid"` for a well-formed file. It makes no claim
about a design. A check solves a private copy and returns one result per rule,
including missing targets. The exit code is 0 for a passing design, 1 for unmet
rules, and 2 for invalid input or an unreadable project. Pass `-` for the
requirements file to read JSON from standard input. For unsaved work, use
`"$cad" --live check-requirements product.requirements.json`.

A minimal door rule can be written before choosing a hinge location.

```json
{
  "version": 1,
  "assembly": "Vehicle",
  "rules": [
    {
      "id": "door.rear.left",
      "type": "rotation",
      "target": "RearDoor_Left",
      "axis": "Z",
      "rangeDeg": [-65, 0],
      "maxStepDeg": 5,
      "movesWith": ["RearDoorGlass_Left", "RearPullHandle_Left"],
      "stationary": ["CabinFloorDeck"]
    }
  ]
}
```

## Agent loop

Start the editor and point your agent's MCP client at PuppyCAD. Give the
server an absolute path to the agreed file. The editor can start with an
empty project. For a remote project, add `--server URL --project SLUG`.

```json
{
  "command": "/path/to/puppycad/workdir/flexscript/puppycad",
  "args": ["--mcp", "--requirements", "/path/to/product.requirements.json"]
}
```

1. Call `cad_check_requirements` with `{}`. Read `spec` and each failed ID.
2. Change the candidate with a coherent `cad_apply` batch. A successful edit
   returns its own `ok` plus a fresh report under `requirements`. A full
   `cad_set_doc` replacement receives the same checks.
3. Inspect `requirements.results`. For a collision, read `instanceA` and
   `instanceB` along with `failedAtDeg` for a hinge or `failedAtMm` for a slide.
   If a mate cannot reach the target, compare its stops and command range
   with the required travel.
   For a pose mismatch, compare `expectedPose` with `actualPose` for the
   reported instance.
4. Repeat on the design. Keep the criteria and checking policy intact.
   Recheck after the final save. Claim success only when the complete report
   says `passed: true`. If the constraints conflict or the available operations
   cannot make progress, report the unmet IDs and evidence.

The connected agent proposes changes. PuppyCAD evaluates the document after
each successful batch. An unmet rule leaves the edit available for continued
work. The server reads the file once and rejects attempts to override the
pinned rules in a tool call. Restart the server to adopt a reviewed change.
Without `--requirements`, call `cad_check_requirements` with a `requirements`
object to run a one-off check. The local Python MCP bridge accepts the same
option. The live RPC command is `check_requirements` with a `requirements` object.

## Rule types

| Type | Required fields beyond `id` and `type` | What passes |
| --- | --- | --- |
| `present` | `instances` | Every listed name or ID resolves to one unsuppressed occurrence with solid geometry. |
| `rotation` | `target`, `axis`, `rangeDeg` | The target reaches both travel limits and returns to its saved home pose. The checker tests for interference at poses and along the motion path. |
| `electricSlide` | `target`, `axis`, `rangeMm`, `motor`, `motorPartNumber`, `control`, `powerPath` | The specified switch and motor have an installed power path. The commanded stroke and return must work, including a check for interference between poses. |
| `mechanical` | None | MRC and any requested sweeps or named checks have zero errors, at most `maxWarnings` warnings (default 0), at least `minConnections` checked connections (default 0), and full coverage of instance pairs. Support, physical contact and BOM checks must be enabled. |
| `bomUsage` | None | The BOM is nonempty, every quantity is allocated and the links resolve. Optional positive integer `minLines` and `minQuantity` protect against a shrinking bill. |
| `mass` | None | Every BOM unit has a known mass with zero quantity mismatches (`massComplete: true`). Optional `maxMassKg`, `minMassKg`, `centerOfMassBoundsMm` (`minMm`, `maxMm`), and `requireLocated` enforce weight and center-of-gravity budgets. |
| `structural` | None | Spaceframe beam FEA converges (`beam_fea`). Optional `minTorsionalStiffnessNmPerDeg`, `minSafetyFactor`, `minBucklingFactor`, `maxDisplacementMm`, `snapMm`, and explicit `model` enforce chassis stiffness and strength targets. |
| `aero` | None | Aerodynamic analysis succeeds (`aero`). Optional `maxFrontalAreaM2`, `maxCdA`, `maxWhPerKm`, `speedKmh`, `cd`, `massKg`, `batteryKwh`, `crr`, and `runCfd` (`nx`, `ny`, `nz`, `steps`) enforce drag and EV efficiency targets. |

The checker rejects empty rule lists, duplicate IDs, unknown rule types and
misspelled fields. A missing or ambiguous assembly fails the check. Version 1
targets a native v4 assembly. It expects one evaluated solid per occurrence.

## Mechanical acceptance

The [OpenCar geometry rules](../examples/opencar-geometry.requirements.json)
show how to require specific clearances, tolerance allowances, joint and
cable coverage, and access for assembly, tools and maintenance. A mechanical
rule can request `sweepJoints`, a clip by `animation`, or both. Add a named
`motion` in `checks` to move multiple inputs together. Include a `pinch` or
`ground` check to follow a gap or the lowest point of a moving assembly.

The report includes `jointCoverage`, `collisionCount`, `clearanceCount` and
the results in `checks`. For a sweep, inspect both `sweepComplete` and the
rule's `passed` field. A complete sweep can find a collision. The
[mechanical checks guide](mechanical-checks.md) covers the JSON fields,
contact allowances, search resolution and limits of each check.

### Required mechanical connections

Use `connectionPaths` in a `mechanical` rule when the order of the parts
matters. This example follows a wheel into the steering knuckle.

```json
{
  "id": "front.left.mount",
  "type": "mechanical",
  "connectionPaths": [{
    "id": "wheel.to.knuckle",
    "instances": ["Rim_FrontLeft", "FrontRotor_Left", "Hub_FrontLeft",
                  "BearingHousing_FL", "SteeringKnuckle_Left"],
    "kinds": ["bolted", "bolted", "revolute_joint", "bolted"]
  }]
}
```

Give each path a unique ID and at least two distinct installed instances.
Use instance names or IDs. Every adjacent pair needs a direct mechanical
connection that passed inspection in this assembly. Either orientation
counts. A positioning mate, a cable or a detour through other parts cannot
fill a missing link. The optional `kinds` array specifies one exact
connection kind per pair. Omit it to accept any passing non-cable kind.

Inspect `results[].connectionPaths[]` even if other mechanical checks fail.
Each row includes the matched connection IDs in order. A break identifies
the first missing pair by `aId` and `bId`, or reports an invalid instance.
Path resolution has a separate time budget after the mechanical checks.
If resolution stops early, the path fails even when every resolved link passed.
This tests the declared connections and their existing geometry checks.
It cannot establish weld quality, joint strength or fatigue life.

The optional [OpenCar design](../README.md#local-designs)
includes the saved assembly and ten paths from tires to cabin floor. Six run
through the suspension arms and four run through the spring seats and towers.
Two more paths follow the rear drive outputs to their tires through three
splined connections, two bolted interfaces and a bead seat on each side.
Its separate frame example requires physical support at every member.

The full car also lists the door liners, release handles, controls, bins and
speaker parts in each door's `movesWith` array. The window rules check those
same parts as stationary obstacles while the glass travels. This distinguishes
the two motions even though the window and liner share a door. The static
clearance rule still applies to fitted trim and display layers.

Within one requirement evaluation the checker builds the home-position mesh
once for the selected assembly. Mechanical rules reuse it and run their own
contact, clearance and motion checks. Each new evaluation starts from the
current project.

## Rotation

- `drive` names the occurrence on the child side of the input revolute mate.
  It defaults to `target`. A coupled output can use a different input. Both
  front wheel rules in [OpenCar](../examples/opencar.requirements.json) use
  the left steering knuckle so disconnecting the linkage fails the right side.
- `axis` is positive world `X`, `Y`, or `Z`. The signed endpoints in
  `rangeDeg` are absolute drive angles. `homeDeg` defaults to 0 and must match
  the saved actuator angle. Travel must span at least 0.1° and may extend up
  to 360° on either side of home. The check respects existing joint stops
  and command ranges. A passive hinge can be driven on the private copy.
- `homePose` optionally specifies the target's required starting pose in world
  coordinates. For example, `{"translationMm":[0,825,0],"rotationDeg":[0,0,0]}`
  fixes a closed door's position and orientation using PuppyCAD's XYZ
  convention. Use it when an agent must preserve the parked position.
  Otherwise the saved pose defines the starting point for the cycle.
- `pivotMm` optionally fixes a point on the world axis as `[x, y, z]`.
  Otherwise the checker uses the input's parent connector. The target and
  every occurrence in `movesWith` must follow the same rigid transformation.
  Members of `stationary` must keep their original world poses. The comparison
  allows 0.05 mm per translation component and 0.0002 per rotation coefficient.
- `continuous: true` requires a complete revolution from home and no joint
  stops. For example, use `rangeDeg: [0, 360]` for a wheel. Intermediate checks
  distinguish a turning wheel from a stationary one. The test covers the
  specified revolution and return.
- `maxStepDeg` is an integer from 1 to 90, default 15. Each nonzero leg has at
  least two intervals. If the interval exceeds 1°, the checker also probes 1°
  inside both ends. It tests changed bodies against the assembly, including
  adjacent parts and objects hidden from ordinary collision checks. Rigidly
  attached pairs have constant relative geometry and need one home check.

Include a mechanical rule alongside the movement rules for a moving product.
Each rotation rule starts at home and moves one input plus its coupled
outputs. The checker also searches the intervening rigid motion for mesh
collisions. Use an animation or a named motion to exercise independent inputs
together. These CAD checks provide no physical validation of loads, durability
or road safety.

## Electric slides

[OpenCar](../examples/opencar.requirements.json) has one rule for each door
window. With the doors shut, each front pane must lower 475 mm and each rear
pane 465 mm. These distances put the tops of the panes below their respective
sills. Each pane must return to the specified closed `homePose`. The door,
floor and other three panes must stay still throughout that window's test.

```json
{
  "id": "window.front.left",
  "type": "electricSlide",
  "target": "FrontDoorGlass_Left",
  "axis": "Z",
  "rangeMm": [-475, 0],
  "maxStepMm": 10,
  "homePose": {"translationMm": [0, 839, 0], "rotationDeg": [0, 0, 0]},
  "motor": "WindowLift_FL",
  "motorPartNumber": "5G4-837-461-REG",
  "control": "WindowControls_FL",
  "powerPath": ["HingeBoot_FL", "DashLoom", "PDU_12V", "AuxBattery_12V_LFP"],
  "stationary": ["FrontDoor_Left", "CabinFloorDeck", "FrontDoorGlass_Right", "RearDoorGlass_Left", "RearDoorGlass_Right"]
}
```

The target must be on side B of one unlocked prismatic mate. The drive
displacement follows connector A's local Z. The checker compares the solved
motion against the rule's world axis, including the orientation of the pane.
Both mechanical stops and the motor's command range must cover `rangeMm`,
which includes zero and spans at least 0.1 mm. The check starts at zero,
visits each nonzero endpoint and returns to zero. `maxStepMm` defaults to 10
and accepts integers from 1 to 100. Each leg has at least two intervals.
For wider intervals the checker also samples 1 mm inside each endpoint.
`homePose`, `movesWith` and `stationary` follow the same conventions as rotation.

The drive stores instance IDs. The rule can use names or IDs. All hardware
must resolve to distinct, unsuppressed solid occurrences that stay in place.
The motor's `part` allocation must match `motorPartNumber` and target the pane.
The switch must target that motor, and the first harness must target both.
Each adjacent pair in `powerPath` needs a `part` allocation linking the two
instances in either direction. Include at least the harness and the supply.
These checks use the assembly's BOM links. Electrical continuity, current,
motor force and anti-pinch performance require separate verification.

For example, after removing the fixed joint on the front left pane, the
following `cad_apply` operation installs the drive using OpenCar's connector
frames and hardware IDs.

```json
{
  "op": "add_mate", "name": "Glass FL", "type": "prismatic",
  "a": {"instance": "FrontDoor_Left", "position": [-959.5, 14, -345]},
  "b": {"instance": "FrontDoorGlass_Left", "position": [0, 0, 0]},
  "limits": [-475, 0],
  "electricDrive": {
    "motorId": "inst-572", "controlId": "inst-578",
    "powerPath": ["inst-580", "inst-729", "inst-693", "inst-66"],
    "commandRangeMm": [-475, 0], "positionMm": 0
  }
}
```

Use an absolute `distanceMm` for a switch command. Send zero to raise the
pane again. An incorrect control, a disconnected path or a command outside
either range causes the edit to fail.

```json
{"op":"drive_mate","mate":"Glass FL","control":"WindowControls_FL","distanceMm":-475}
```

To animate the drive, use `set_keyframe` with `distanceMm` as its sole pose
field. The Motion panel's **+ Key** records the current displacement.
Sweep a clip with all four tracks to check simultaneous travel.

## BOM usage

To find purchases with no use anywhere in the current project, query all
assemblies and the project's PCB placements.

```sh
workdir/flexscript/puppycad --project model.pcad query --bom-usage | jq '.bomUsage.unusedInProject'
```

The parts list and usage check each start a fresh time budget after the query
lists the geometry. If the check times out, the query returns an error and a
product rule reports `unavailable`. Only a completed check can report unused
items or quantity mismatches.

Without an assembly filter, `bomUsage.assembliesChecked` is the number of
assemblies searched. `unusedInProject` lists each BOM ID with zero uses in
all of them. The other fields describe the active or first assembly. This
keeps alternative configurations from multiplying the purchasing quantities.
With no assemblies, loose parts have zero installed occurrences.

To check a specific assembly, including all of its required quantities, use
the assembly name or ID.

```sh
workdir/flexscript/puppycad --project model.pcad query --bom-usage --assembly Vehicle
```

The same information is available from `cad_query` with `include_bom_usage`
set to true. Read `bomUsage.unused`, `bomUsage.mismatches`, and
`bomUsage.issues`. A [BOM rule](../examples/opencar-bom.requirements.json)
makes them part of the acceptance decision for the rule file's assembly.
The report counts the scoped
PuppyCAD BOM, including grouped component placements and actuators attached
to mates. It does not scan unrelated projects. Quantity floors protect counts,
while named `present` rules protect particular parts.

For a custom purchase, use `part_id`, `actuator_id`, or `component_id` to link
the actual design object. For supplies or hardware without standalone solids,
attach a `bomUses` list to the receiving assembly instance. For example, a
portion of the instance JSON could read as follows.

```json
{
  "bomUses": [
    {
      "itemId": "clip-pack",
      "method": "hardware",
      "role": "Retain the window harness",
      "quantity": 2,
      "targets": ["inst-window-harness"]
    }
  ]
}
```

Each entry needs a custom BOM item ID, positive integer quantity, method,
and role. Methods are `part`, `hardware`, `installation`, `kit`, `seal`,
`process`, `route`, `connection`, or `insert`. Targets must resolve to other
instances. Routes need destinations. Connections and inserts also need
`connectionId`, the opposite endpoint, and the matching mounting hole count.
A connection's fastener must match the BOM part number. A `part` allocation
must match the occurrence's part and have quantity one. Free-text notes alone
cannot count as allocations.

## Mass

A `mass` rule checks the assembly's estimated and overridden mass properties
without allowing partial totals to pass a weight target.

```json
{
  "version": 1,
  "assembly": "Vehicle",
  "rules": [
    {
      "id": "curb.weight",
      "type": "mass",
      "maxMassKg": 600,
      "requireLocated": true,
      "centerOfMassBoundsMm": {
        "minMm": [-500, -500, 100],
        "maxMm": [500, 500, 900]
      }
    }
  ]
}
```

Optional fields beyond `id`, `type`, and `description`:

- `maxMassKg` / `minMassKg`: positive numbers up to `1000000000` with at most six decimal places (`minMassKg <= maxMassKg`).
- `requireLocated`: boolean requiring every mass-bearing unit to have placed closed solid geometry so `centerOfMassMm` is complete.
- `centerOfMassBoundsMm`: `{ "minMm": [x, y, z], "maxMm": [x, y, z] }` world-coordinate bounds (in mm) for the assembly center of mass. Setting `centerOfMassBoundsMm` also requires all mass-bearing items to be located.

Checks run in order:

1. `bom_mass_mismatch`: BOM quantities disagree with installed occurrences.
2. `unknown_mass`: one or more BOM units lack a valid mass override, explicit density, or known bulk material density on a manufactured closed solid (`massComplete: false`, `totalMassKg: null`). Purchased items require an explicit `massKg` or `densityKgM3` rather than inferring mass from display material.
3. `mass_exceeded` / `mass_below_minimum`: `totalMassKg` violates `maxMassKg` or `minMassKg`.
4. `unlocated_mass`: `requireLocated` or `centerOfMassBoundsMm` was requested, but one or more mass-bearing items lack a closed placed solid (`unlocatedMassQuantity > 0`).
5. `center_of_mass_out_of_bounds`: `centerOfMassMm` falls outside `centerOfMassBoundsMm`.

## Regression checks

Run the file, live editor and server checks together with the SDK's Flexscript
test runner. The build prepares the native editor, WASM and server.

```sh
./build.sh test tests/requirements*.flex tests/mcp.flex -v
```

`requirements.flex` exercises file-based checks, BOM allocation, power path
failures and a mid-stroke obstruction. The live tests also install a powered
slide, operate the switch, save keyframes and reopen the project.
`requirements_live.flex` and `mcp.flex` exercise both local MCP bridges under
Xvfb. `requirements_remote.flex` starts a blank product with pinned rules on
a temporary FlexDB server, checks a first revision with insufficient travel
and reopens the repaired design.
