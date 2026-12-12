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
3. Inspect `requirements.results`. If a collision occurs, look at
   `failedAtDeg`, `instanceA`, and `instanceB`. If a mate cannot reach the
   target, compare its stops and command range with the required travel.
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
| `rotation` | `target`, `axis`, `rangeDeg` | The target reaches both travel limits and returns to its saved home pose without interference at the sampled positions. |
| `mechanical` | None | Static MRC has zero errors, at most `maxWarnings` warnings (default 0), at least `minConnections` checked connections (default 0), and full coverage of instance pairs. Support, physical contact and BOM checks must be enabled. |
| `bomUsage` | None | The BOM is nonempty, every quantity is allocated and the links resolve. Optional positive integer `minLines` and `minQuantity` protect against a shrinking bill. |

The checker rejects empty rule lists, duplicate IDs, unknown rule types and
misspelled fields. A missing or ambiguous assembly fails the check. Version 1
targets a native v4 assembly. It expects one evaluated solid per occurrence.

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

Static MRC and sampled movement answer different questions. Include both for
a moving product. Each rotation rule starts at home and moves one input plus
its coupled outputs. Check simultaneous independent inputs with an animation
sweep. A sampled pass can miss interference between samples. These are CAD
checks and provide no physical validation of loads, durability or road safety.

## BOM usage

To find purchases with no use anywhere in the current project, query all
assemblies and the project's PCB placements.

```sh
workdir/flexscript/puppycad --project model.pcad query --bom-usage | jq '.bomUsage.unusedInProject'
```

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

## Regression checks

Run the file, live editor and server checks together with the SDK's Flexscript
test runner. The build prepares the native editor, WASM and server.

```sh
./build.sh test tests/requirements*.flex tests/mcp.flex -v
```

`requirements.flex` exercises file-based checks and BOM allocation.
`requirements_live.flex` and `mcp.flex` exercise both local MCP bridges under
Xvfb. `requirements_remote.flex` starts a blank product with pinned rules on
a temporary FlexDB server, checks a first revision with insufficient travel
and reopens the repaired design.
