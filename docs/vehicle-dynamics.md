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

## Driving the slalom

Open the full EV-1 or rolling chassis in View mode. Choose **Drive** or
press **D**. The car starts at rest. Follow the dashed guide through five
offset pairs of cones, then brake and hold the whole car inside the green
box. The clock shows simulation time. The course closes after 60 seconds.

| Action | Controls |
| --- | --- |
| Accelerate and brake | Hold **W / S** or **↑ / ↓**. Drag either bar for partial pedal travel. |
| Steer left and right | Hold **A / D** or **← / →**. Drag the steering slider for an analog command. Release to centre. |
| Run a fresh demonstration | **G** or **Run demo**. Press any driving key, drag a control or choose **Take wheel** to take over from the current state. |
| Pause or resume | **Space**. Losing focus pauses and clears held inputs. A driving input resumes manual driving. |
| Cut electric steering assist | **E** disconnects the motor on an equipped car, even while paused. Use **R** or a new demo to restore power. |
| Reset to the starting line | **R**. A live drive only runs forward. Reset clears the controls, steering, pedal ramps, course score and solver state. |
| Change perspective | **C** changes between chase and overhead. Drag to orbit, scroll to zoom and press **Home** to refit. |
| Return to View mode | **Esc** restores the previous camera and product pose. Driving never writes a motion clip or a mate. |

The wheel shows driver angle. FL and FR show the individual front knuckle
angles after the steering gear and tie rods respond. The pedal bars show effective travel
after rate limits and brake priority. The mini-map exaggerates lateral
distance. The solver advances in 10 ms control intervals, with up to three
intervals per displayed frame. A slow machine can run below real time.
The native GL driving view sends solved transforms to the GPU while the
dynamics stay on the CPU. The normal CPU pose path remains available.

### Driver and scoring

The driver uses **estimated** values. Handwheel to crank ratio is 15:1,
with a 600°/s handwheel slew limit and a cubic spline between commands.
With a dynamic column the spline's successive demand increments also
limit handwheel acceleration to 6,000°/s². This avoids an instantaneous
reversal of the modeled rim inertia when a key is released.
The EV-1's ±32° crank range gives ±480° at the wheel. Holding a steering
key moves the target more slowly as ground speed rises. The compliant gear
still solves its own motion under tire and linkage loads.

At full travel the rear axle requests up to 1,500 N·m, limited to 75 kW
using mean rear wheel speed at the start of each control interval. Pedal
fraction `p` scales available torque by `p (1 + p) / 2`. Full accelerator
application takes about 0.34 s. Full brake application takes about 0.17 s
and requests 3,200 N·m of total capacity distributed using the profile's
front bias. Braking cuts traction first. Releasing the brake with the
accelerator held ramps drive back in. These are command estimates.
The model has no ABS, stability control, regeneration or battery limits.

The demo looks ahead along the guide using actual speed, position and
heading. It converts the desired wheel angle to a crank demand using
the linkage gain at centre. It reduces speed twice through the gates, accelerates again,
then estimates the necessary braking from speed and remaining distance.
Only steering and axle/brake torques enter the dynamics. The sketched
line imposes no position or speed constraint.

Gate centres alternate between +2.4 and −2.4 m at X = 25, 49, 73, 97
and 121 m. Cone bases have a 0.20 m radius and 4.2 m centre spacing.
Scoring checks a yawed 4.06 × 1.90 m EV-1 rectangle against the bases
and ±6.5 m road edges at every accepted integration step, independent of
the requested sample interval. The fixed rectangle is an approximation,
including on other chassis. Cone contact ends the attempt without applying
an impact force. The rear must clear both cones for gate credit.

The stop box spans X = 147–155 m and Y = ±2.2 m. The entire rectangle
must remain inside at no more than 0.10 m/s for 500 ms with brake applied.
With locking brakes all four rotors must also hold. The run ends on the
first 10 ms control boundary after a terminal event. `course.status` is
`running`, `finished`, `cone`, `missed`, `offCourse`, `overshoot` or
`timeout`. A successful analysis can report a failed attempt.

## Electric power steering

In **Suspension**, play **EPS park** and **EPS off** to compare the
effort needed to follow the same wheel motion with the brakes held.
**EPS cut** opens the motor circuit 2.3 s into that manoeuvre.
**EPS effort** instead applies a torque to a free steering wheel. It
shows how far the driver can turn the wheels with a given effort.
The slalom uses the angle-following driver. Press **E** during a drive
to lose assistance. The displayed hand torque tells you what that driver
would need to supply. The keyboard and gamepad provide no force feedback.

The EV-1 uses a torsion sensor between the rim and lower shaft. A motor
assists the lower shaft through a worm reducer. The mechanical path to
the existing 15:1 gear, Ackermann cranks, rods and tires stays engaged.
For the general architecture see [Bosch column assist](https://www.bosch-mobility.com/en/solutions/steering-systems/electric-power-steering-with-servo-unit-on-the-steering-column/)
and [an example of EPS dynamics and control](https://www.mdpi.com/1999-4893/12/3/57).
The EV-1 values below are design estimates. They are not measurements
or specifications of a production system.

### Installing and running a column

Install `eps` alongside a compliant `steering` model in
`data.vehicleDynamics`. This complete example uses SI units with the
suffix exceptions shown. `efficiency` is the reducer's nominal forward
efficiency. `motorNmPerA` also sets back EMF in V per rad/s.

```json
{
  "eps": {
    "supplyV": 13.5, "reduction": 10, "motorNmPerA": 0.0544,
    "resistanceOhm": 0.08, "inductanceMh": 0.32,
    "currentLimitA": 55, "currentLoopMs": 0.8, "efficiency": 0.90,
    "handwheelInertiaKgM2": 0.026, "outputInertiaKgM2": 0.00012,
    "rotorInertiaKgM2": 0.00010347,
    "sensorNmPerRad": 125, "sensorDampingNmsPerRad": 2.4,
    "returnDampingNmsPerRad": 0.45, "deadbandNm": 0.25,
    "parkingGain": 4.8, "highSpeedGain": 0.55, "halfGainKmh": 24,
    "ambientC": 25, "heatCapacityJPerK": 350, "coolingWPerK": 2.4,
    "derateC": 90, "cutoffC": 130
  }
}
```

An installed column defaults to `assist`. A request's `eps` object
replaces the study's `eps` override, then inherits any missing physical
parameters from the installed profile. `"eps":{}` therefore enables the
standard column on an older study. Use `"mode":"manual"` to open the
circuit and retain the passive column. `"mode":"bypass"` alone selects
the legacy gear-only experiment with no dynamic column or EPS readings.
The older OpenCar suspension and geometry benchmarks explicitly use
that mode to keep their reference loads reproducible.

```sh
cad=workdir/flexscript/puppycad
car=designs/opencar/OpenCar-EV1.pcad.ir
"$cad" --project "$car" analyze vehicle '{"study":"EPS park","sampleMs":10}' > workdir/park.json
"$cad" --project "$car" analyze vehicle '{"study":"EPS off","sampleMs":10}' > workdir/off.json
"$cad" --project "$car" analyze vehicle '{"study":"EPS cut","durationMs":2800,"sampleMs":5}' > workdir/cut.json
"$cad" --project "$car" analyze vehicle '{"study":"EPS effort","eps":{"mode":"manual"},"sampleMs":10}' > workdir/free.json
"$cad" --project "$car" analyze vehicle '{"study":"EPS park","eps":{"initialC":116},"sampleMs":10}' > workdir/hot.json
"$cad" --project "$car" analyze vehicle '{"course":"slalom","eps":{"fault":"sensor","faultMs":4200},"sampleMs":100}' > workdir/fault.json
```

Use `handTorqueNm` in place of `steerDeg` throughout a non-course run
to give the rim its own inertia and let it move under the applied torque.
A zero torque releases the rim. A zero angle holds it centred. In an
angle study the solver includes rim acceleration, drag and torsion-bar
reaction in the required hand torque. For either input the measured
`sensorNm` only includes the elastic bar torque. The bar has a parallel
damper and an additional mechanical load path beyond 5.5° of relative
rotation. The travel stops have finite stiffness.

### Assist, motor and thermal model

Let θ be the handwheel angle, φ the lower column angle and N the motor
reduction. The lower shaft sees the motor's reflected inertia `N² Jrotor`,
the torque transmitted through the sensor and the geared reaction from
the steering linkage. Its speed and the rim speed are relative to the
cabin. The reducer assumes fixed engagement. The model omits backlash,
tooth deflection, unpowered motor cogging, mounting flex, rotor reaction
on the body and electrical switching ripple.

- At speed `v` the torque gain is `fast + (park − fast)/(1 + (v/knee)²)`.
  Boost acts on elastic torque outside a symmetric deadband. A lead term
  of `1.5 (θ′ − φ′)` and a damping term `−returnDampingNmsPerRad φ′`
  shape the transient. Divide by `N Kt` to obtain the target current.
- The model integrates `L di/dt = V − R(T) i − Kt N φ′`. The voltage
  command compensates back EMF and resistance and closes a first-order
  current loop within the available supply voltage. Torque before gear
  losses is `N Kt i`. A smoothed friction torque opposes rotation in
  either direction. A fixed 95% bridge draws 3 W while enabled and
  dissipates negative terminal power in a clamp.
- Winding heat input is `i²R(T)` with `R(T) = R25 [1 + 0.0039 (T − 25)]`.
  Cooling scales with the difference from ambient. `initialC` defaults
  to ambient. The current **target** limit falls linearly from `derateC`
  to zero at `cutoffC` and recovers when the winding cools. Inductance and
  voltage saturation can make actual current differ from the target.
- Supply below 9 V, a programmed `power` or `sensor` failure at `faultMs`,
  or measured current over 110% of the nominal limit opens the circuit
  until reset. The ideal clamp takes the remaining magnetic energy at
  the trip tick. Shaft angles and speeds remain continuous. This is a
  fault-response experiment with ideal detection and disconnection.
  There is no model of sensor diagnosis, a seized gear or a failed switch.

Read `state.eps` or `samples[].eps` for hand effort, twist, assist torque,
motor speed, equivalent winding current (`currentA`), DC input (`busA`,
`busW`), winding temperature, status and limiting flags. Top-level `eps`
records peaks over accepted steps, any limiting, `tripMs` on disconnection
and cumulative energy. A sparse trace can miss the peak. The electrical
balance accounts for bus work, shaft work, reducer friction, magnetic
storage, copper, bridge and clamp losses. The thermal balance compares
copper loss with winding storage and cooling. `energy.steeringJ` combines
driver and assist work. Adding electrical input again would double-count
assist. Compare `electricalErrorJ`, `thermalErrorJ` and the vehicle's
`balanceErrorJ`, then repeat with `stepUs:125`. A small residual checks
the equations and integrator. Real steering effort, stability and failure
behaviour still need measurements on hardware.

## Reproducible runs

```sh
cad=workdir/flexscript/puppycad
car=designs/opencar/Rolling-Chassis.pcad.ir

# Five-gate feedback driver from rest to a complete stop
"$cad" --project "$car" analyze vehicle '{"course":"slalom","sampleMs":100}' > workdir/slalom.json

# Recorded control changes. Steer left, unwind and brake.
"$cad" --project "$car" analyze vehicle '{
  "course":"slalom","durationMs":4200,"sampleMs":100,
  "controls":[{"timeMs":0,"accelerator":0.8,"steering":0.2},
              {"timeMs":1200,"steering":0},
              {"timeMs":2000,"accelerator":0,"brake":0.65}]
}' > workdir/pedals.json

# Time histories including t=0 and the end of the run
"$cad" --project "$car" analyze vehicle '{"study":"Speed bump","sampleMs":10}' > workdir/bump.json

# Final assembly poses and joint values (23 on a bypassed EV-1)
"$cad" --simulate "$car" --animation veh-bump --duration 1100 > workdir/pose.json

# Sample selected moving pairs using their triangle meshes
"$cad" --project "$car" analyze vehicle designs/opencar/Suspension-check.json > workdir/gaps.json
"$cad" --project "$car" analyze vehicle designs/opencar/Joint-check.json > workdir/joints.json

# Inspect stops, steering under load and braking across a grip boundary
"$cad" --project "$car" analyze vehicle '{"durationMs":0,"steeringSweep":true}' > workdir/steering.json
"$cad" --project "$car" analyze vehicle designs/opencar/Ackermann-check.json > workdir/steer-gaps.json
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
| `course` | `"slalom"` starts from rest on a flat road. Takes up to 60,000 ms by default. Duration and sample intervals must be multiples of 10 ms. Mutually exclusive with `study`, `inputs`, `speedKmh` and `road`. Omit `controls` to run the demo. |
| `controls` | Course only. Up to 6,000 records, each with strictly increasing `timeMs` on 10 ms boundaries. `steering` is −1 to +1 (positive left). `accelerator` and `brake` are 0 to 1. Values round to 0.001. The driver holds omitted channels at their previous requests, initially zero. An empty list leaves the car at rest. |
| `speedKmh` | Initial forward speed, also used to initialize spin. Coasting speed changes under road and drag loads. |
| `inputs` | Up to 256 strictly increasing `timeMs` keys. Omitted channels retain the last value. Starts from zero unless a key at time zero supplies an initial step. Smooth quintic ramps join successive keys. |
| Key fields | `steerDeg` sets the nominal crank command, equivalent to 15 times that angle at the handwheel. Alternatively use `handTorqueNm` (−30 to +30 N·m) on a dynamic EPS column. `driveNm` is total rear axle torque. `brakeNm` sets total brake torque capacity before distribution across axles and wheels. `postsMm` gives four independent vertical road offsets. |
| `road` | Up to 64 raised cosines. Each has `startM` from the initial front axle, `lengthM` over 0.05 m, signed `heightMm` and optional `wheels`, e.g. `["FL","RL"]`. Heights add. Profiles are functions of world X, extruded along Y, with wheel masks independent of lateral displacement. |
| `payloadKg`, `payloadXmm` | Centreline point mass at the sprung CG height, added after initial trim. Updates CG and pitch/yaw inertia via the parallel axis theorem. |
| `sprungMassKg`, `sprungCgMm`, `inertiaKgM2` | Nominal sprung body mass, centreline CG and diagonal principal moments about that CG. Changing these recomputes trim. |
| `friction`, `brakeFrontFraction`, `dragAreaM2`, `rollingResistance` | Friction coefficient, front brake fraction, equivalent drag area and rolling resistance coefficient. |
| `splitFriction` | E.g. `{"left":0.18,"right":0.9,"centerYmm":0,"transitionMm":100}`. Cubic smoothstep across this width in **world Y**. Positive side is left. Supply all four fields. Set to `false` before overriding `friction` on a split study. |
| `brakeModel` | `"locking"` solves for a static brake reaction at zero bearing speed. `"regularized"` smooths torque near zero. |
| `steering` | Shared actuator parameters or `{"model":"prescribed"}` to impose the crank position. |
| `eps` | [Electric column steering](#electric-power-steering) on an equipped vehicle. Use `{"mode":"manual"}` to turn off motor torque while retaining the shaft, sensor, compliance and reflected rotor inertia. |
| `steeringSweep` | Set to `true` to add steering geometry at nominal ride height and straight-ahead toe through suspension travel. Independent of the selected study and its sampled loads. |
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
- `steeringWheelDeg` is the handwheel angle. For angle input, dividing it by 15 gives
  `steerCommandDeg`. For torque input, read `handTorqueNm` instead. With column assist the gear receives `eps.columnDeg`
  divided by 15, after sensor twist. `crankDeg` is the
  actuator output and `steerDeg` the individual knuckle angle. A positive
  angle turns the car left. Read `steeringTorqueNm` for
  drive torque and `steeringLoadNm` for the reaction demand at the output.
  At each front wheel, `steerGain` is the local change in knuckle angle
  per unit of crank angle with the suspension held. `steeringMomentArmMm`
  is the magnitude of the tie rod's moment arm about the steering axis.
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
  `payloadKg`, `payloadXmm`, `inputs`, `road`, `eps`, `splitFriction` and `manualRig`. Set
  `parameterSource` to explain the data's provenance.
- Store left-side hardpoints in millimetres. Each axle needs `wheelMm`,
  `pivotMm`, `lowerMm` and `topMm` at nominal trim. The front also uses
  `crankMm` and `steeringArmMm`. Specify `crankArmMm` for an independent
  inner arm. The rear shaft uses the lateral distances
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
  The front `innerTieMm` anchor checks the crank pin. For contact edges,
  `endpoint` is 0 or 1. Only declared datums are checked. After geometry edits, update
  the profile and check all affected hardpoints.
- On a full vehicle, `bindings.FL.handwheel` can name a single root
  occurrence, such as `["inst-149"]` on the EV-1. Set its installed
  origin on the column axis and its local +Z toward the driver. Place
  the hub, buttons and spokes below that occurrence. Keep the stalks
  on the fixed column. The overlay rotates the wheel through the
  driver's input angle. Steering compliance acts downstream. This
  optional pose adds no independent degree of freedom.
- For an equipped full assembly, install the three optional roots
  `bindings.FL.epsInput`, `epsOutput` and `epsRotor` together, one
  instance ID in each array. Put each origin on its own axis and local
  +Z along positive rotation. The upper spindle follows the steering
  wheel, the lower one follows the loaded output and the rotor multiplies
  output rotation by `reduction`. Fastened children inherit these poses.
  A bypassed study turns both sides together. A solver-only profile
  can omit all three geometry roots.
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

The CPU solver uses SI units and 64-bit floats. OpenCar has **20 mechanical
degrees of freedom** in Drive before contact constraints. The six coordinates of the
[sprung body](https://www.mathworks.com/help/vdynblks/ref/vehiclebody6dof.html),
four suspension coordinates and four
[wheel spins](https://www.mathworks.com/help/vdynblks/ref/combinedslipwheel2dof.html)
form the base 14. The shared gear adds one and the two ends of each
anti-roll bar add four. A compliant column adds one output shaft. Using
driver torque in place of a prescribed rim angle adds the free rim,
giving 21. Bypassing the column retains the 19-coordinate test rig.
The tread has two first-order deflections per shear point, 32 in total
on OpenCar. Motor current and winding temperature add two first-order
states on a dynamic column. The model omits frame flex,
distributed arm inertia, detailed bushing motion, gear backlash, ABS and
tire heating. It cannot establish joint strength or fatigue life.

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

### Ackermann steering

The two front cranks rotate together. Each knuckle turns independently
to keep its own tie rod at the installed length. The EV-1 uses different
crank and knuckle arms so the inside wheel turns farther in a corner.
At nominal ride height, 32° left at the cranks gives 32.00° at the left
wheel and 24.64° at the right. Turning right mirrors the result. A loaded
study can differ because of tire forces, actuator compliance and bump steer.

In the left-front profile, the inner ball centre is `crankMm + crankArmMm`
and the outer is `lowerMm + steeringArmMm` at rest. Both arm vectors
include their vertical offsets. The solver uses the full 3D distance between
the balls. Omitting `crankArmMm` copies `steeringArmMm` and preserves
the original parallelogram geometry. At centre, both arms must give a
finite positive steering gain. In the CAD assembly the corresponding
planar `four_bar` uses the projected length between the pins at trim.

Run `analyze vehicle '{"durationMs":0,"steeringSweep":true}'` to isolate
the geometry. The `steeringSweep` object contains

- `atTrim` with 65 evenly spaced crank inputs between the two steering
  limits. Each row gives the signed wheel angles, moment arms, gains and
  low-speed reference errors. Positive steering is left. For error, use
  the magnitude of the outside angle minus its target at the same inside
  angle. A positive value means the outside wheel steers too far.
- `bumpSteer` with 13 front-left toe samples at zero crank angle.
  `ballTravelMm` runs from 60 mm of droop to 60 mm of compression, clipped
  to the configured limits. This is ball travel, not road height.
- The maximum absolute errors, shortest moment arm, centre gain, tie
  length and worst tie closure residual across the relevant samples.
  These are sampled measurements. They do not bound all possible poses.

The [low-speed Ackermann relation](https://www.mathworks.com/help/vdynblks/ref/steeringsystem.html)
uses wheelbase `L`, lateral separation `T` and inside angle `i`. The target
is `atan2(L sin(i), L cos(i) + T sin(i))`. The expression stays finite
at straight ahead. `idealOuterDeg` uses nominal tire track. For wheels
whose hubs rotate about offset upright axes, `kingpinIdealOuterDeg`
uses the pivot spacing at trim. On the EV-1 those separations are
1,520 mm and 1,432 mm respectively. Neither reference commands the
knuckles or predicts high-speed tire slip.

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
PUPPYCAD_OPENCAR_DIR="$PWD/designs/opencar" ./build.sh test tests/vehicle.flex tests/vehicle_compliance.flex tests/vehicle_opencar.flex tests/vehicle_drive.flex tests/vehicle_steering.flex tests/vehicle_eps.flex tests/window/vehicle.flex tests/window/vehicle_drive.flex tests/window/view_mode.flex -v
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
