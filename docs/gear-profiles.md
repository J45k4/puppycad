# Involute spur gears

Generate one full 2D boundary with the PuppyCAD CLI. This example produces
a positively shifted pinion with 13 teeth.

```sh
flexscript build
./workdir/flexscript/puppycad --gear-profile - >pinion.json <<'JSON'
{
  "teeth": 13,
  "moduleMm": 0.75,
  "pressureAngleDeg": 20,
  "profileShift": 0.3,
  "thinningMm": 0.03375,
  "tipReliefMm": 0.03,
  "filletMm": 0.165,
  "flankSegments": 64,
  "filletSegments": 24,
  "arcSegments": 8
}
JSON
```

Pass a file in place of `-` to read JSON from disk. For the mating
78-tooth ring in a 24.375 mm centre-distance pair, use the same settings
with `"teeth":78` and `"internal":true`. The two equal profile shifts
preserve the reference centre distance for this **internal** pair.
The ring needs an outer rim, a mounting arrangement and adequate wall
thickness. Those belong to the part that uses the contour.

## Inputs

| Field | Default | Meaning |
| --- | --- | --- |
| `teeth` | required | Integer from 6 to 400 |
| `moduleMm` | required | Reference module from 0.05 to 25 mm, with pitch diameter at most 4800 mm |
| `pressureAngleDeg` | 20 | Reference pressure angle from 14 to 35 degrees |
| `internal` | false | Generate the boundary of the opening of a ring gear |
| `phaseDeg` | 0 | Counterclockwise rotation about the origin. At zero, +X bisects a tooth on an external gear or a space on an internal gear |
| `profileShift` | 0 | Dimensionless rack shift coefficient from −1 to +1 |
| `thinningMm` | 0 | Total decrease in circular tooth thickness at the pitch circle, from 0 to half the module |
| `tipReliefMm` | 0 | Radial truncation of the addendum from 0 to half the module. The involute itself stays unchanged |
| `filletMm` | 0.22 × module | Tangent root radius from 0.001 mm to half the module |
| `flankSegments` | 8 | Segments per involute flank, 4–128 |
| `filletSegments` | 3 | Segments per blend, 2–64 |
| `arcSegments` | 2 | Segments per tooth tip or root land, 1–64 |

Use decimal millimetres with at most six fractional digits. The point
budget is 32,768 including space for a possible radial extension. Individual
faceted CAD nodes have their own mesh limits. Keep the high-resolution
profile for reference and specify a coarser one for animations.

## Geometry and checks

`pointsMm` contains counterclockwise XY pairs. Close the polygon from
the last point to the first. Extrude it for a solid gear, or subtract the
extrusion from an annular blank for an internal gear. Coordinates are
rounded to 0.000001 mm.

`chordErrorBoundMm` is a conservative distance bound between the specified
curve and its sampled boundary. For each arc or flank, linear interpolation
contributes at most the maximum norm of the second derivative times the
squared parameter increment divided by eight. With rotation angle or
involute roll as parameter, that norm is the radius. The reported bound
also includes 0.000004 mm for rounding and a possible tiny radial extension.
This only covers the points returned by the command. Simplifying a mesh,
cutting the part or specifying a different tool introduces other errors.

The output includes the pitch, base, tip, root and fillet join diameters,
pitch tooth thickness, base half-angle in radians and the dimensionless
involute parameters `startRoll` and `tipRoll`. With base radius
`rb` and roll `t`, the radius is `rb × sqrt(1 + t²)` and the angle from
the symmetry axis is `baseHalfAngleRad − t + atan(t)`. The roll decreases
towards the tip for a ring gear. When an external root blend ends below
the base circle, its tangent continues radially to the base.

The generator screens for [undercut from a standard full-depth rack](https://gearsolutions.com/departments/tooth-tips/addendum-modification-and-undercut/)
on external teeth using `x ≥ 1 − z × sin²(α) / 2`. It also rejects pointed
tips, overlapping blends and missing active involutes. A fillet in this
profile is a tangent circular arc. A particular hob or shaper can generate
a different root transition.

Check the mating profiles together over a tooth period and at the intended
operating centre distance. Verify active line of action, contact ratio,
tooth timing, clearances under the drawing tolerances, cutter access,
rim and root strength, surface treatment and lubricant with the actual
manufacturing process. A sampled clearance at the unloaded nominal position
cannot predict assembled backlash or load capacity.

See also [mechanical checks](mechanical-checks.md#axial-assembly-and-bearing-fits)
for assembly order and shaft fits.
