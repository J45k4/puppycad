# Motor analysis

Use the native editor's **MRC → Motor** tab or right-click an occurrence
in the assembly viewport and choose **Analyse motor**. This reviews the
active assembly. Its profile selects the actual occurrences. Right-clicking
a motor in a larger robot does not extract a new subassembly.

Select a study on the left. **Winding** shows the coil sides, **Magnetic
field** shows the sampled torque and **Drive cycle** shows demand and,
when available, delivered torque. The plot spans all simulated repetitions.
The orange line marks limited torque. On a trip the plot ends at the
last simulated interval. **Geometry** and **Assembly** appear
when the profile requests measurements or saved mechanical checks. Use
**Case** to cycle between the base and alternatives, **Copy JSON** for the
report, and **Refresh** after editing the profile. The report is read-only.

## Try it

Build with the [matching Flexscript checkout](../README.md#build-and-run).
The [bench profile](../examples/motors/bench.json) supplies its own
dimensions. The assembly file here only provides a document to open.

```sh
cad=workdir/flexscript/puppycad
"$cad" --project tests/fixtures/assembly.pcad analyze motor examples/motors/bench.json
"$cad" --project tests/fixtures/assembly.pcad analyze electromagnetics examples/motors/field-refinement.json
"$cad" --project tests/fixtures/assembly.pcad analyze winding '{"slots":24,"poles":28,"coilPitchSlots":1}'
```

For the UI, copy a profile next to a copy of the model, preserving the
full filename including its extension.

```sh
mkdir -p workdir/motor-demo
cp tests/fixtures/assembly.pcad workdir/motor-demo/bench.pcad
cp examples/motors/bench.json workdir/motor-demo/bench.pcad.motor.json
```

Open `workdir/motor-demo/bench.pcad`. If it starts on **Base**, press
**F6** twice to reach **Arm assembly**, then choose **MRC → Motor**.
The editor checks the active item's `data.motorAnalysis` first. Otherwise
it reads the sibling `.motor.json` file when the panel opens or refreshes
(JSON object, regular file, up to 1 MiB). Without either it can measure
a QDD using `Stator`, `Magnets` and `RotorBell` around the Z axis through
the origin. If present, `WindingPacks` enables the slot section. Automatic
detection can include up to 48 saved bearing-fit and assembly-path checks.
Other assemblies need an explicit profile.

The CLI accepts an object or JSON file as the last argument. MCP accepts
`cad_analyze` with `{"kind":"motor","spec":{...}}`. The live socket accepts
`{"cmd":"analyze","kind":"motor",...}` with the study fields at the top
level. A request without an explicit profile can use the embedded object
or QDD detection. These analysis calls do not read local companion files.
The desktop live operation `{"op":"open_mrc","filter":"motor","select":"drive_cycle"}`
opens the panel. Inspect `motorPanel` in the live status.

## Read the result

Check `status` and `issues`, then follow each finding to its study. A CLI
exit code of zero or `ok: true` means the calculation ran. Only `passed: true`
indicates every requested check in that report passed. Treat
`unverified` as missing evidence, `failed` as a breached criterion, and
`invalid` as an input error. A failed limit can coexist with missing data.
The base report keeps its own status even when a variant fails. Inspect
each `variants[]` entry separately.

The `motor` profile takes study objects under the nine keys below. For an
individual analysis pass that study's fields directly. Linked inputs such
as `drivePeak` and `driveTap` require a combined profile. See the matching
Flexscript checkout's `libs/cad/motor.md` for formulas, units and fields.

| Study | What to check |
| --- | --- |
| `winding` | Phase and polarity of each coil, balance, harmonics, fill, wire length, cold resistance and current density |
| `electromagnetics` | Slotted 2D field, tooth and yoke flux, back EMF, inductance, torque, ripple, steel limit and optional nonlinear operating points |
| `thermal_network` | Conduction and convection, steady and transient node temperatures, temperature margins |
| `gear_analysis` | Tooth contact, backlash, root/contact stress, parallel paths, losses and wear |
| `tolerance_stack` | Signed manufacturing and thermal extremes, optional axial mesh probes |
| `bearing_load` | Equivalent load, preload band and basic rating life |
| `power_integrity` | DC tap loads, voltage drops, trace and contact heating, bus rise under regeneration |
| `fatigue` | Rainflow cycles, mean stress correction, damage and repeatable load blocks |
| `drive_cycle` | Requested and available torque, temperature derating, voltage and current limits, motoring and braking energy |

The [bench example](../examples/motors/bench.json) uses synthetic values,
including the steel, cooling data and material allowables. It includes a
20-turn winding, a lower current limit, thinner magnets, a 3:1 gear set
and a case with less heat capacity. Only the current-limited and thinner
magnet cases miss the example torque demand. The separate
[refinement example](../examples/motors/field-refinement.json) demonstrates
why the torque constant can look stable while cogging and ripple remain
mesh-sensitive. Its tight thresholds deliberately produce `unverified`.

## Shepherd QDD-85 left knee

With the [designs checkout](../README.md#local-designs), run the actual
H5 assembly and [knee profile](../examples/motors/shepherd-knee.json).

```sh
model=designs/qdd/foc48/direct/QDD-85-LeftKneePitch-XT30-H5.pcad.ir
cad=workdir/flexscript/puppycad
"$cad" --project "$model" analyze motor examples/motors/shepherd-knee.json
mkdir -p workdir/motor-demo
cp "$model" workdir/motor-demo/knee.pcad.ir
cp examples/motors/shepherd-knee.json workdir/motor-demo/knee.pcad.ir.motor.json
```

Open the local `knee.pcad.ir` copy for the same study in the editor.
This is a screening exercise with several distinct sources of evidence.

- **Geometry.** The H5 mesh gives a 10.28 mm stator stack, approximately
  10.13 mm axial overlap and a 0.45 mm radial vertex-envelope gap. The
  midplane resolves 24 open slots. The pack outline provides about
  49.08 mm² per slot before allowances for insulation and placement.
  The idealized magnetic model uses these section dimensions. Edge runout,
  eccentricity, deflection, local slot details and actual copper are unknown.
  The 28 poles are a design input. A ring mesh cannot establish magnetization.
- **Mounting.** One saved bearing-fit rule and 18 assembly paths pass on
  this revision. A separate 24-ray probe between `Carrier` and `InnerClamp`
  at radius 12.4 mm measures 0.20 mm against the example 0.50 mm criterion
  from [THK's general mounting guidance](https://www.thk.com/eu/en/products/cross_roller_ring/cross_roller_ring/design/0002/).
  The profile uses zero dimensional allowances for this nominal comparison.
  Confirm the actual clearance, fasteners, preload and tolerances with the
  bearing supplier.
- **Loads.** The motion is a copy of the R34 simulated wide squat in
  `shepherd/r34/wide-squat/data/R34-wide-motion.csv`. Use the negative
  of all 331 `knee_bend_deg` samples for positive extension, and the first
  330 `LeftKneePitch_Nm` values as interval loads at 30 Hz. Inertia, gravity
  and damping terms are zero because the supplied torque already represents
  demand. Over 11 seconds this gives 19.084 Nm RMS and 33.062 Nm absolute
  peak. The profile screens those against **targets** of 14 and 38 Nm.
  A short block's RMS above a continuous target calls for a thermal study.
  It cannot establish whether a motor can complete one squat.
- **Gears.** The tooth counts, tip radii and active flank data are from
  `qdd/joints/family.py` and `qdd/joints/gearset.py`. The 30/35 external
  and 13/78 internal pairs produce 8:1 reduction. The example uses nominal
  centers and backlash. Ideal equal sharing across three planets is a
  reference load only. Load distribution, efficiency, material limits and
  wear data still need evidence.

The earlier estimate of 20.20 Nm RMS in `qdd/joints/BENCH.md` used the
more heavily loaded knee and an updated P1 mass model. This profile
replays only the available R34 left-knee trace. The two numbers refer
to different load studies.

The profile intentionally omits unknown inputs. Before relying on output
torque, add a winding schedule and measured resistance, magnet and steel
data, and validate the field against back EMF and torque measurements.
Drive the network with measured losses, case cooling and current limits.
Characterize the supply's ability to accept returned energy. Check the
gear and bearing load spectra with the chosen suppliers. No software
report authorizes energizing an actuator or releases it for production.

### Compare the clamp gap and shoulder height

The gap and the carrier shoulder share a face. Compare them together
using [THK's section sketch](https://www.thk.com/eu/assets/images/products/cross_roller_ring_en_design_img_10.png)
and [general dimensions](https://www.thk.com/eu/assets/images/products/cross_roller_ring_en_design_img_09.png).
An independent section check on the H5 knee gives these nominal values.

| Dimension | H5 section | General guide for an 8 mm bearing |
| --- | --- | --- |
| F, flange thickness at the inner-race land | 5.05 mm | 4.00–9.60 mm |
| H, carrier face above the bearing seat | 7.88 mm | 7.90–8.00 mm |
| S, relief under the flange | 0.20 mm | 0.50 mm |

At radius 26 mm the seat is at Z 42.80, the bearing top at 50.80 and the
plate top at 55.85 mm. At radius 12.4 mm the carrier face is at 50.68
and the clamp underside at 50.88 mm. Lowering the carrier face alone to
increase S would reduce H further. Confirm both dimensions with the
bearing supplier. The knee profile probes S. This separate H calculation
uses the measured coordinates as literals, so remeasure after CAD edits.

```sh
"$cad" --project "$model" analyze tolerance_stack '{"terms":[{"nominalMm":50.68,"sign":1,"minusMm":0,"plusMm":0},{"nominalMm":42.80,"sign":-1,"minusMm":0,"plusMm":0}],"minMm":7.90,"maxMm":8}'
```

### Exercise the field solver on the H5 section

The [H5 magnetic example](../examples/motors/shepherd-field.json) adds
hypothetical wire, steel, remanence and operating values to the measured
H5 envelope. This separate experiment deliberately keeps those assumptions
out of the knee load report.

```sh
"$cad" --project "$model" analyze motor examples/motors/shepherd-field.json
```

On the H5 left knee, the example winding occupies about 52% of the pack
outline including insulation. Refining from 4,608 to 13,248 nodes changes
the predicted torque constant by about 1.24%. The finer linear solution
reaches 2.33 T against the example's 1.8 T knee. It fails the magnetic
check and its torque constant is withheld from the drive. This demonstrates
the data flow and the sensitivity check. Real magnetic limits need an
identified lamination and measured material curve.

## Regression tests

```sh
flexscript build
flexscript test tests/motor.flex tests/motor_panel.flex tests/mcp_service.flex -v
PUPPYCAD_QDD85_IR="$PWD/designs/qdd/foc48/direct/QDD-85-LeftKneePitch-XT30-H5.pcad.ir" flexscript test tests/motor.flex tests/motor_panel.flex -v
```

The second run also checks the local assembly when that file is available.
The desktop suite uses the native headless Xvfb harness.
