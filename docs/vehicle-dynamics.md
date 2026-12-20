# Vehicle dynamics

Open a profiled assembly with the native viewer. In the PuppyCAD checkout
with the local designs linked under `designs/`, run

```sh
./build.sh build
./run.sh --view-mode designs/opencar/Rolling-Chassis.pcad.ir
```

Choose **Suspension** or press **S**, select **Speed bump**, then **Play**.
The full EV-1 and both damper detail assemblies support the same studies.
For individual wheel inputs choose **Manual rig**. The four post commands
are in front left, front right, rear left, rear right order (FL, FR, RL,
RR). Each click adds a smooth ±10 mm move over 240 ms, limited to ±60 mm.
Rewinding and entering a new command replaces later commands. **Reset**
clears them. **Space** toggles playback, **R** resets, **←** and **→** step
20 ms, **Home** fits the car and **Esc** returns to the previous inspection
pose. The camera follows planar position and heading, leaving roll, pitch
and heave visible. On a flat **Split grip** road it follows position only.
The car turns relative to the yellow boundary. Blue indicates lower grip.
Four horizontal traces show when the brakes hold, in FL, FR, RL, RR order.

**Reading the rig.** Half scale on each load gauge is the nominal trim
load. A green post or road edge turns orange at zero load. Amber timeline
segments mark lost tire contact and red ticks mark stabilizer impacts.
Choose **FL**, **FR**, **RL** or **RR** under **Link view** on a bound
assembly to see the moving parts in body coordinates. The loaded lever
or link turns gold. **Prev hit** and **Next hit** seek to the first whole
millisecond at or after a recorded impact. Some contacts last less than a
frame. The event table retains their times and impulses. **All** restores
the previous camera. The detail views share the same simulation clock.

This is a numerical design study with **estimated parameters and idealized
joints**. It does not establish that the as-drawn joints can articulate or
that the car has been physically validated. See the designs repository's
`opencar/Suspension.md` for current assumptions and hardware issues.

## Reproducible runs

```sh
cad=workdir/flexscript/puppycad
car=designs/opencar/Rolling-Chassis.pcad.ir

# Time histories including t=0 and the end of the run
"$cad" --project "$car" analyze vehicle '{"study":"Speed bump","sampleMs":10}' > workdir/bump.json

# Final assembly poses and joint values (23 on the EV-1)
"$cad" --simulate "$car" --animation veh-bump --duration 1100 > workdir/pose.json

# Sample selected moving pairs using their triangle meshes
"$cad" --project "$car" analyze vehicle designs/opencar/Suspension-check.json > workdir/gaps.json
"$cad" --project "$car" analyze vehicle designs/opencar/Joint-check.json > workdir/joints.json

# Inspect stops, steering under load and braking across a grip boundary
"$cad" --project "$car" analyze vehicle designs/opencar/Stabilizer-check.json > workdir/bar.json
"$cad" --project "$car" analyze vehicle designs/opencar/Wishbone-check.json > workdir/arm.json
"$cad" --project "$car" analyze vehicle '{"study":"Full lock","stepUs":125}' > workdir/lock.json
"$cad" --project "$car" analyze vehicle '{"study":"Split grip","sampleMs":10}' > workdir/split.json
"$cad" --project "$car" analyze vehicle '{"study":"Split grip","splitFriction":false,"friction":0.9}' > workdir/uniform.json

# An unsaved study with a different rear spring rate and rebound curve
"$cad" --project "$car" analyze vehicle '{
  "durationMs":1200, "sampleMs":5,
  "rear":{"springNPerMm":80,"damperCurve":[[-1,-2100],[-0.1,-300],[0,0],[0.1,140],[1,1300]]},
  "inputs":[{"timeMs":200},{"timeMs":450,"postsMm":[0,0,30,0]}]
}' > workdir/post.json
```

The `--simulate` default is the profile's `defaultStudy`. Select a study by
name or clip ID. With no study, `analyze vehicle` starts at rest on level
ground and runs for 1,000 ms unless overridden. Pass an object or JSON
file. Request fields override the saved study or vehicle profile for that
run. Lists replace the saved lists. An input typo fails the request.

The same interface is available over the live socket with
`{"cmd":"analyze","kind":"vehicle","study":"Braking"}` or MCP
`cad_analyze` with `{"kind":"vehicle","spec":{"study":"Braking"}}`.
Live `status` exposes the current `viewMode.vehicle` sample. Analysis runs
are independent of interactive playback, including manual post edits.

### Inputs

| Field | Meaning |
| --- | --- |
| `durationMs`, `stepUs`, `sampleMs` | Run for 0–60,000 ms. Use 125, 250, 500 (default) or 1,000 µs nominal steps. See `requestedStepUs` and effective `stepUs` below. Integer sample intervals, up to 601 samples. Omit sampling or supply 0 for final state only. |
| `speedKmh` | Initial forward speed, also used to initialize spin. Coasting speed changes under road and drag loads. |
| `inputs` | Up to 256 strictly increasing `timeMs` keys. Omitted channels retain the last value. Starts from zero unless a key at time zero supplies an initial step. Smooth quintic ramps join successive keys. |
| Key fields | `steerDeg` commands both front cranks. `driveNm` is total rear axle torque. `brakeNm` sets total brake torque capacity before distribution across axles and wheels. `postsMm` gives four independent vertical road offsets. |
| `road` | Up to 64 raised cosines. Each has `startM` from the initial front axle, `lengthM` over 0.05 m, signed `heightMm` and optional `wheels`, e.g. `["FL","RL"]`. Heights add. Profiles are functions of world X, extruded along Y, with wheel masks independent of lateral displacement. |
| `payloadKg`, `payloadXmm` | Centreline point mass at the sprung CG height, added after initial trim. Updates CG and pitch/yaw inertia via the parallel axis theorem. |
| `sprungMassKg`, `sprungCgMm`, `inertiaKgM2` | Nominal sprung body mass, centreline CG and diagonal principal moments about that CG. Changing these recomputes trim. |
| `friction`, `brakeFrontFraction`, `dragAreaM2`, `rollingResistance` | Friction coefficient, front brake fraction, equivalent drag area and rolling resistance coefficient. |
| `splitFriction` | E.g. `{"left":0.18,"right":0.9,"centerYmm":0,"transitionMm":100}`. Cubic smoothstep across this width in **world Y**. Positive side is left. Supply all four fields. Set to `false` before overriding `friction` on a split study. |
| `brakeModel` | `"locking"` solves for a static brake reaction at zero bearing speed. `"regularized"` smooths torque near zero. |
| `steering` | Shared actuator parameters or `{"model":"prescribed"}` to impose the crank position. |
| `contactModel` | Use `"envelope"` for distributed road contact or `"point"` for a local tangent-plane sensitivity check. |
| `front`, `rear` | Overrides for the two wheels of that axle, listed below. |
| `includePoses`, `clearancePairs` | Return final component poses and joint values, or check 1–16 pairs of occurrence IDs or unique names. |

**Axle data** uses per-corner `unsprungKg`, axial `wheelInertiaKgM2`,
optional `transverseInertiaKgM2` for both perpendicular axes,
`springNPerMm`, `compressionNsPerM`, `reboundNsPerM`,
`antiRollNPerMm`, `bumpGapMm`, `compressionLimitMm`,
`extensionLimitMm` and `bumpNPerMm2`. For a measured damper, use
`damperCurve` in place of scalar overrides. Supply 3–64 increasing
[shaft velocity in m/s, resisting force in N] pairs including rebound
(negative), [0,0] and compression (positive). Linear interpolation holds
the end forces outside the measured range. Force must dissipate energy.

**Steering.** The `"compliant"` model needs `inertiaKgM2`,
`stiffnessNmPerRad`, `dampingNmsPerRad`, `torqueLimitNm`, `stopNmPerRad`
and `stopNmsPerRad`. All values refer to the synchronized output cranks.
A profile without this object prescribes the angle. The prescribed model
retains tie-rod closure and reports the demanded torque and knuckle travel.

**Stabilizers.** On each equipped axle a `stabilizer` object selects
`"model":"torsion"` and defines the shaft, the two levers and their
links. Use `outerDiameterMm`, `innerDiameterMm`, `activeLengthMm`,
`shearModulusMPa`, `dampingNmsPerRad`, `leverInertiaKgM2`,
`pivotDampingNmsPerRad`, `linkNPerMm` and `linkNsPerM`. A measured
`stiffnessNmPerRad` can override the calculated shaft rate. Each axle
may use its own model. The linkage geometry and optional contact surfaces
are specified below.

For a moving drop link provide `stabilizer.dropLink`. This example uses
the estimated front left OpenCar hardware in its installed orientation.

```json
{
  "leverInertiaKgM2": 0.000378,
  "dropLink": {
    "massKg": 0.605983,
    "centerFromEyeMm": [-14.710043, 0, 206.852361],
    "inertiaTensorKgM2": [0.007843, 0.008396, 0.000567, 0, 0.00115, 0]
  }
}
```

Use the centroid minus `barEyeMm` for the offset. Use the centroidal
tensor from `query --mass` in XX, YY, ZZ, XY, XZ, YZ order, including
the signs of its off-diagonal entries. The solver mirrors the Y offset
and XY and YZ entries for the right side. Include the two links in the
sprung mass, CG and inertia at trim. In this mode `leverInertiaKgM2`
includes the lever, shaft share and fasteners only. Omitting `dropLink`
from the profile or passing `false` in a request uses the specified
constant lever inertia alone. For a comparison with an equivalent lumped
inertia, supply both `dropLink: false` and the desired total inertia.

Without this object, or with `"stabilizer":{"model":"equivalent"}`,
`antiRollNPerMm` couples the two suspension coordinates directly.
`linkStopNPerMm` and `linkStopNsPerM` add compliance only at loss of
rigid linkage closure. These two fields default to zero. This older
model has no lever inertia or impacts. Torsion mode ignores the stored
equivalent rates and rejects run overrides of them to avoid double counting.

Tire parameters are `tireNPerMm` and `tireNsPerM` radially, plus
`slipStiffnessN`, `corneringNPerRad`, `camberNPerRad`,
`relaxationMm` [longitudinal, lateral] and `treadDampingNsPerM`.
Set `contactWidthMm` to the active tread width to sample four points.
`trailFraction` sets the low-slip rolling trail as a fraction of patch
length. A zero width returns to the single shear state pair per tire.
Measure the spring, damper and tire curves, inertias, actual trim and
available travel before using results for a particular car.

## How to read the output

- The final `state` and optional `samples` contain body motion, acceleration,
  applied commands, `energy` and `wheels.FL` through `wheels.RR`. Positive X
  is forward, Y left, Z up. Positive pitch lowers the nose. Positive
  `travelMm` is hub rise relative to the body, while positive `strokeMm`
  shortens the damper. At the front these differ from the lower ball
  joint's vertical coordinate.
- `loadN` is normal force. `roadMm` is the input surface under the hub.
  `effectiveRoadMm` is the equivalent contact plane at that X.
  `footprintRegions` counts overlapping intervals and `footprintMm`
  measures the resultant of their chords. The vertical envelope uses an
  XZ section. The finite-width friction model reports the mean `friction`
  across its sample points, `aligningMomentNm`, `turnRateRadPerSec` and
  `linearTrailMm`. The latter is a linear reference.
- `steerCommandDeg` is the input, `crankDeg` the actuator output and
  `steerDeg` the individual knuckle angle. Read `steeringTorqueNm` for
  drive torque and `steeringLoadNm` for the reaction demand at the output.
  `steerStopNm` opposes overtravel. `steerOvertravelDeg` is signed.
- `ballJointTiltDeg` is the angle between the front wishbone socket and
  lower stud axes. The wishbone and yoke each rotate about X. Turning the
  knuckle around the stud leaves its axis unchanged. `innerTieTiltDeg`
  and `outerTieTiltDeg` measure how far the rod leaves each pin's normal
  plane. The rear readings are signed `rearFootSwivelDeg`, `cvAngleDeg`
  and `cvExtensionMm`. Corner summaries give the peak magnitudes, including
  `maxBallJointTiltDeg`. These measure articulation demand. A component's
  actual angular range requires a separate check.
- `spinRadPerSec` is absolute axial speed. `bearingRadPerSec` is relative
  to the caliper. A held brake has zero relative speed even when the axle
  rotates with the chassis. Wheel `brakeNm` is the signed resisting torque
  subtracted from the free shaft torque. Compare its magnitude with
  `brakeCapacityNm`. The body-level `brakeNm` is the requested capacity.
- `barAngleDeg` is the lever angle relative to the body. `barTwistDeg`
  subtracts the opposite lever's angle. `shaftTorqueNm` is the elastic
  component. `nominalPeakShearMPa` uses that torque on the assumed
  straight round section. Bends, joint stress and failure are outside
  this estimate.
- `dropLinkErrorMm` is the length change needed for ideal closure at the
  nearest attainable bar angle. In torsion mode `linkDeflectionMm` gives
  the actual effective extension and `linkForceN` includes damping.
  `linkReactionN` is the generalized force toward compression. In
  equivalent mode `linkStopN` comes from the geometric mismatch alone.
  A nonpositive `linkMomentArmMm` signals dead centre or inversion.
- `effectiveLeverInertiaKgM2` is the instantaneous inertia about the
  pivot with body and jounce fixed. With a moving link, `linkCenterWorldM`
  and `linkVelocityMps` use world axes. `linkAngularVelocityRadPerSec` is
  the absolute angular velocity resolved in body axes. The corner summary
  gives the bare inertia, `dropLinkMassKg` and signed `linkPreloadN`.
- `summary` accumulates peaks at accepted nominal steps, independently of
  `sampleMs`. `airborneIntervalsMs` and `brakeHoldIntervalsMs` give
  [start, end] pairs from the event solver. The totals `airborneMs` and
  `brakeHoldMs` include all intervals. The first 128 intervals and first
  128 impact events of each type per wheel are retained. The counts
  and `*LogTruncated` flags indicate any omitted records.
- `subframeEvents` and `wishboneEvents` give `timeMs`, `closingMps`,
  `impulseNs` and `lossJ`. Front contacts identify the striking part.
  `subframeForceN` and `wishboneForceN` are sustained contact forces.
  An instantaneous impulse has no resolved peak force. The corresponding
  `*ImpulseNs` totals include impulses passed through an already seated
  lever. `*TransferredNs` counts that portion separately.
- `firstLinkLimitMs`, `firstOverCenterMs` and `firstSteerLimitMs` use the
  nominal step grid. `springRateAtWheelNPerMm` is the spring rate times
  the squared trim motion ratio. Inspect `warnings`, `stabilizerReachable`,
  `stabilizerOverCenter`, `subframeContact`, `wishboneContact` and
  `withinContactMap` separately. `withinTravelLimits` covers damper
  compression/extension, coil bind and knuckle angle only.
- `instances` gives `posMm` and a row-major `basis` for each occurrence.
  Full vehicles use world space. Section views retain their mount datum.
  The axial spring and boot maps in these records describe nominal end
  motion. The renderer additionally shapes the turns, tread and bar.
- `sampledClearances` checks the requested mesh pairs at the **output
  samples** or just the final pose if sampling is off. When requesting
  `clearancePairs`, look up the same index in the summary, in
  `state.clearances` and in each sample's `clearances` array. Read
  `overlap` separately from `gapMm`. A zero gap can mean touching,
  rounding to zero, or overlapping. It gives no penetration depth.
  Nominal tire meshes are flagged. Each end of a shared bar follows its
  own lever and the connecting triangles deform. The common body transform
  cancels. A clearance query is diagnostic. Only the contact surfaces
  configured in the dynamics profile can generate stabilizer impulses. Checking a
  few pairs or instants cannot exclude other collisions or intermediate
  interference. Use this path for a dynamic clip.

## Capture

```sh
"$cad" --render "$car" workdir/bump.png --clean --studio --no-planes --animation veh-bump --at 1100
"$cad" --render "$car" workdir/bump.mp4 --clean --studio --no-planes --hud designs/opencar/Suspension.hud.json --record

# With that document open in a live viewer
"$cad" --live screenshot workdir/close-up.png --animation veh-bump --at 1090 --clean --no-planes
"$cad" --live record workdir/crossing.mp4 --animation veh-bump --frames 90 --clean --no-planes
```

An explicit live capture runs the selected study separately, preserving
the operator's paused position and post commands. Selecting the active
manual study replays its command history through the requested time.
The MCP `cad_screenshot` tool accepts `animation`, `at_ms` and `hud`.

The native HUD reads numeric channels from the primary pane at the
simulation time for each frame. A body channel takes the form
`{"title":"Pitch","channel":"pitchDeg","unit":"°","min":-3,"max":3}`.
For a wheel use `{"title":"Tire load","channel":"loadN","corner":"FL","unit":" N","min":0,"max":9000}`.
A pane can set `"contactPads":true`. Separate linked documents must have
matching studies. A timeline may time-stretch selected intervals.

## Assembly contract

The selected assembly's `data.vehicleDynamics` uses schema
`puppycad-vehicle-1`. Copy the small
[four-post fixture](../tests/fixtures/physics/four-post.pcad) as a starting
point. For the real linkage and authored part groups see the rolling chassis.
A study is an entry in `data.animations`, for example

```json
{
  "id": "veh-bump", "name": "Speed bump", "mode": "physics",
  "durationMs": 2700, "fps": 30, "loop": false, "tracks": [],
  "vehicle": {
    "speedKmh": 30,
    "road": [{"startM": 4.5, "lengthM": 2.8, "heightMm": 45}]
  }
}
```

- Set `defaultStudy` to a saved name or ID. The viewer's **Suspension**
  entry requires a default. A study may store `stepUs`, `speedKmh`,
  `payloadKg`, `payloadXmm`, `inputs`, `road`, `splitFriction` and `manualRig`. Set
  `parameterSource` to explain the data's provenance.
- Store left-side hardpoints in millimetres. Each axle needs `wheelMm`,
  `pivotMm`, `lowerMm` and `topMm` at nominal trim. The front also uses
  `crankMm` and `steeringArmMm`. The rear shaft uses the lateral distances
  `cvInnerMm` and `cvOuterMm`. Y is mirrored for right-hand parts. Add
  `barCenterMm`, `barEyeMm` and `linkTopMm` together for a stabilizer.
- Use `springEndsMm` and `bootEndsMm` for the installed lower and upper
  Z values. Provide either a measured spring rate or the wire and turn
  data in `coil`. With both, the measured rate takes precedence and
  `geometricSpringNPerMm` remains in the output as a cross-check.
- In `bindings`, map each corner's roles to arrays of occurrence IDs.
  Unassigned children inherit the nearest bound ancestor along active
  mates. Other parts stay with the body. Map the tire separately from the
  wheel. The solver checks `tireCenterLocalMm` and each axle's `anchors`
  against the solved rest poses within 0.05 mm. An anchor uses the first
  bound ID of its `role`, its `localMm` point and the axle datum named by
  `point`. A `rightLocalMm` override handles opposite installations.
  For contact edges, `endpoint` is 0 or 1. Only declared datums are checked. After geometry edits, update
  the profile and check all affected hardpoints.
- A detail assembly supplies `sectionCorner` and `sectionOriginMm` and
  binds that corner's damper. Dynamics still integrate all four wheels.
- The mechanism overlay leaves the saved mate graph and design history
  intact. Ordinary rigid-body and keyframe clips retain their own paths.
  Editing the assembly topology alone does not author a new dynamics model.

### Defining stabilizer contact

Choose contact features from the installed assembly. Check the motion
against the meshes again after changing the hardware. The machinery
assumes a symmetric installation and the given contact topology.

| Object under `stabilizer` | Required geometry |
| --- | --- |
| `subframe` | A rearward lever rotates about body Y. `vertexXZmm` locates its critical vertex relative to the shaft. `topZmm` is the horizontal support height in body coordinates. Supply `frameId` and `frameTopLocalMm` together to check a fixed datum on the actual frame. |
| `wishbone` | Each of `armEdgeMm`, `leverEdgeMm`, `linkEdgeMm` contains two XYZ endpoints in the installed left-side body frame. `jounceMm` brackets the front suspension coordinate at trim. `leverSearchDeg` goes from inside the allowed range toward negative rotation and `linkSearchDeg` toward positive rotation. `skinMm` adds a small numerical clearance. |

A test can disable either surface by passing `false` in its place.
Supply the complete nested contact object when replacing the geometry.

## Equations and limits

The CPU solver uses SI units and 64-bit floats. OpenCar has **19 mechanical
degrees of freedom** before contact constraints. The six coordinates of the
[sprung body](https://www.mathworks.com/help/vdynblks/ref/vehiclebody6dof.html),
four suspension coordinates and four
[wheel spins](https://www.mathworks.com/help/vdynblks/ref/combinedslipwheel2dof.html)
form the base 14. The shared gear adds one and the two ends of each
torsion bar add four. Tread deflections are separate first-order states,
two per shear point, for 32 on OpenCar. The model omits frame flex,
distributed arm inertia, detailed bushing motion, gear backlash, ABS and
temperature effects. It cannot establish joint strength or fatigue life.

### Geometry and force balance

The front wishbone turns around X. A fixed upper mount and an offset
knuckle determine strut lean. For crank angle σ and suspension coordinate
q, solve the tie-rod constraint `D·D = length²` for the knuckle angle.
Differentiating it once and twice gives the velocity Jacobian and the
acceleration bias. This includes bump steer, scrub and steering reaction.
The rear arm rotates about Y. Its moving foot and fixed top determine
damper stroke. Hub, actuator and damper derivatives follow these
mechanisms analytically.

For hub offset r, add `m JᵀJ` to the mass matrix using
`J = [I, −skew(r), ∂r/∂q, ∂r/∂σ]` in the relevant columns. Project forces
less the velocity-dependent inertia terms by Jᵀ. The wheel's axial and
transverse angular momentum contribute to carrier reactions, including
gyroscopic terms. A Cholesky solve couples ten body and suspension
accelerations, or eleven with a compliant gear. Spin and bar acceleration
equations are reduced into that solve. Prescribed steering instead supplies
the crank acceleration and reports the torque needed to maintain it.

At trim, vertical and pitch balance set tire loads. The local damper
motion ratio maps the supported weight to preload. The
[round-wire spring estimate](https://www.mechref.org/mf/Springs/) is
`G d⁴ / (8 D³ N_active)`. Springs can unload. Compression and rebound
damping use shaft speed. Elastomer stop force rises quadratically after
the gap. Compression, extension and estimated coil bind have a finite
4 MN/m end penalty with 12 kN·s/m damping on approach. The solver
flags overtravel even when the penalty arrests it.

### Steering and anti-roll bars

The [steering actuator](https://www.mathworks.com/help/vdynblks/ref/dynamicsteering.html)
applies a torque-limited spring between command and output. Damping acts
between gear and housing. The [knuckle stops](https://www.mathworks.com/help/simscape/ref/rotationalhardstop.html)
apply finite stiffness beyond the specified angle, with approach damping
ramping up over 0.25°. Both suspension and steering coordinates receive
the reaction through the knuckle derivatives.

Each [torsion bar](https://api.projectchrono.org/classchrono_1_1vehicle_1_1_ch_antiroll_bar_r_s_d.html)
has two rotating ends coupled by shaft twist and twist rate.
[Round-shaft torsion](https://www.mechref.org/sol/torsion/) gives
`k = GJ/L`, with `J = π (Do⁴ − Di⁴) / 32`. If e is the extension
between the moving seat and lever eye, the axial link load is
`F = k_link e + c_link de/dt`. Generalized forces follow by virtual
work, `−F ∂e/∂q` and `−F ∂e/∂θ`. The absolute shaft speed includes
body pitch rate. Equal and opposite torques act on the body. Mount
compliance is lumped into the link. A rendered rigid link pivots at
the bar eye, leaving the predicted effective displacement at its seat.

### Moving drop links

The link follows the same shortest rotation from the installed direction
to the current eye-to-seat direction as the displayed part. This assumes
no independent spin about the line of the joints. Given installed unit
direction u, current direction n and its differential dn, the rotation
differential is `(u + n) × dn / (1 + u·n)`. Differentiating again gives
the angular acceleration bias. The centroid can lie away from the pin
line. Its velocity includes translation of the eye and the tangential
velocity from the link rotation.

The solver subtracts each link's installed
[spatial inertia](https://drake.mit.edu/doxygen_cxx/classdrake_1_1multibody_1_1_spatial_inertia.html)
from the sprung body. The remainder can have a nonzero first moment
about the original reference. Each link and the remaining body must
have positive mass and strictly physical
[principal moments](https://drake.mit.edu/doxygen_cxx/classdrake_1_1multibody_1_1_rotational_inertia.html).
At trim the axial preload balances gravity about the lever pivot, then
the spring preload accounts for the force at the seat. The reported
link deflection includes this initial extension.

At each stage the link contributes `m JᵀJ + Wᵀ I W` for its centroid
and angular velocity Jacobians J and W. The projected forces include
gravity, acceleration bias and gyroscopic reaction. For lever equation
`hᵀ a + Iθ θ″ = T`, eliminate θ″ by subtracting `h hᵀ / Iθ` from the
coupled matrix and `h T / Iθ` from the right-hand side. Reuse this row
for stop reactions and impact impulses. The four moving links add no
independent coordinates. Pin translation and inertia away from the bar's
rotation axis are still represented by a lumped rotor and sprung body.

### Hardware stops

The rear lever has a constant angular bound at the frame. Front bounds
move with the wishbone. At 129 suspension positions the solver brackets
each edge contact, checks that the closest points lie on the finite
segments and fits natural cubic splines θ = f(q). A seated arm follows
`θ′ = f′ q′` and `θ″ = f′ q″ + f″ q′²`. An excursion past the authored
domain is extrapolated and flagged. The contact solve uses
[unilateral constraints](https://underactuated.mit.edu/multibody.html)
with zero restitution. It solves simultaneous normal impulses together,
then supports the seated levers until a reaction would become tensile.
There is no friction between these hardware surfaces.

### Tires and brakes

The [road envelope](https://api.projectchrono.org/wheeled_tire.html)
integrates intersections between the circular XZ tire section and road.
Inverting the circular segment area gives equivalent compression. The area
gradient supplies the normal direction and the virtual-work ratio for
radial force and velocity. The free radius is the loaded CAD radius plus
static deflection. The loaded radius sets the rolling lever arm. A radial
spring and damper supply unilateral load.

For finite tread width, four equal-weight
[Gauss points](https://dlmf.nist.gov/3.5) on an equivalent rectangle
sample longitudinal and lateral shear. Each sees the translational slip
plus the local velocity from rotation about the normal. The two rows
share lateral stiffness with a bias toward the trailing row that reverses
with rolling direction and fades at rest. Elasticity, damping and rolling
relaxation retain a [parking scrub response](https://research.chalmers.se/publication/548872/file/548872_Fulltext.pdf#page=178).
A [Dugoff-style saturation function](https://www.mathworks.com/help/vdynblks/ref/dugoffwheel2dof.html)
limits each point's resultant force using its local grip. Integrating
forces and moments gives a steering reaction even at standstill. Grip
vanishes in flight. Equal normal weighting, trail and relaxation are
approximations. Vertical pressure distribution across the width is
unresolved.

The [locking brake](https://doc.modelica.org/om/Modelica.Mechanics.Rotational.Components.Brake.html)
opposes bearing motion up to the commanded capacity. At rest the disc
can follow the caliper while the wheel still turns in world coordinates.
For spindle axis n, the lock requires `spin = n·ω_carrier`.
Differentiate to get `spin′ = L a + b`, including motion of n. Eliminating
the unknown torque adds `I LᵀL` to the mass matrix and
`Lᵀ (freeTorque − I b)` to the right-hand side. Recompute the coupled
reactions if any exceeds its capacity. Held brakes do no relative work.
Finite brake torque cannot transmit an instantaneous hardware impulse,
so recheck the bearing velocities after each impact. The alternate
regularized brake allows low-speed creep. Rolling resistance is smooth
near zero spin in both modes.

### Integration and checks

Classical RK4 advances on an integer microsecond grid. A nominal rotary
mode check can halve `requestedStepUs` down to 125 µs. Inspect `stepUs`
for the actual interval. For each bar, the check evaluates the pole
magnitudes of `I s² + c s + k = 0` at zero and maximum link leverage,
in both common and differential rotation. It uses bare lever inertia
and limits the largest nominal magnitude times the step to two.
This estimate omits coupling to the other moving coordinates.
At a detected change of tire, brake or hardware
contact, bisect the interval, resolve the event and integrate the
remainder. The timing precision is numerical. Short events that begin
and end within one step can be missed. Recheck at a finer step,
especially near impact or a kinematic singularity. Roll or pitch past
one radian terminates the upright model.

The `energy` object records kinetic, gravitational and elastic energy.
`balanceErrorJ` compares the change against integrated post, steering,
drive and signed camber work less tire, damper, stop, brake, drag,
rolling, steering and stabilizer losses. `impactLossJ` accounts for
inelastic impulses. A small residual checks internal consistency.
Validation against a particular car requires independent measurements.

## Regression checks

```sh
PUPPYCAD_OPENCAR_DIR="$PWD/designs/opencar" ./build.sh test tests/vehicle.flex tests/vehicle_compliance.flex tests/vehicle_opencar.flex tests/window/vehicle.flex tests/window/view_mode.flex -v
```

The synthetic fixtures exercise static force balance, a linear quarter-car
reference, free fall and landing time, a known rotor stopping time, shaft
torsion, parking torque, reflected link inertia, contact release, symmetry
and energy. The OpenCar tests compare the link masses, offsets and tensors
against the installed solids using a temporary steel density override.
They also check component pins, mesh gaps, first impacts, brake lock and
timestep refinement. Native window tests use Xvfb with software rendering.
They compare CLI and interactive motion, event histories after rewind,
link close-ups and restoration of the previous inspection pose.
