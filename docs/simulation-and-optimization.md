# Native Simulation & Optimization Stack

PuppyCAD runs a full 4-phase engineering simulation and optimization stack
natively in the Flexscript SDK (`libs/cad/`) with **zero external solvers**,
compatible with native Linux x86-64 (hardware `f64` lowerings), the VM, and
WebAssembly (`flexscript build --target wasm32`).

## Modules (Flexscript SDK `libs/cad/`)

| Phase | Modules | Capabilities |
| --- | --- | --- |
| 1 — Foundation & Frame FEA | `linalg.flex`, `mass.flex`, `section-props.flex`, `profiles.flex`, `shell-audit.flex`, `beam-fea.flex`, `joint-margin.flex`, `size-opt.flex` | Dense Cholesky/LU, sparse CSR+PCG, 3×3 Jacobi eigensolver; 24-material database, exact surface area & 3×3 inertia tensor (Tonon); 2D Green's theorem & analytical section properties (`A, Ixx, Iyy, Z, J`); parametric hollow/tube/I-beam/C-channel/pocketed plate generators; solid-slab shell audit; 3D 6-DOF spaceframe beam FEA (`N·m/deg`, stress, SF, Euler buckling); bolt/weld/adhesive margins; FSD+OC wall-thickness sizing optimizer. |
| 2 — 3D Solid FEA & Topology | `voxel.flex`, `solid-fea.flex`, `topo-opt.flex` | Isotropic Z-column raycast voxelizer (XY-binned parity + conservative surface-fill 3D BFS for watertight hollow assemblies), watertight mesh extraction & binary STL writer; matrix-free Jacobi-PCG 3D H8 linear elastic solid FEA; 3D SIMP topology optimization with cone sensitivity filter and OC bisection. |
| 3 — Aero CFD & EV Range | `aero-metrics.flex`, `lbm-cfd.flex`, `lbm-gpu.flex`, `kernels/lbm_*_rdna.flex`, `lib/hsa.flex` | Exact orthographic projected frontal area rasterizer (`A_f`); EV energy/range estimator (`Wh/km`, `km`, aero share); CPU D3Q19 Smagorinsky LES LBM fallback; **native AMD RDNA4 (`gfx1201`) GPU 3D D3Q19 TRT+Smagorinsky LBM CFD** driven directly via `libhsa-runtime64.so.1` (zero HIP/LLVM) with Mei/Ladd momentum exchange, anechoic absorbing inlet/outlet sponges, moving ground, nose-first `-X` mirroring, and `PCADLBM1` flow-slice export. |
| 4 — Explicit Impact / Crash | `explicit-fem.flex` | Explicit central-difference dynamic elastoplastic corotational shell FEM (`mm, ms, kg, kN, GPa`) with incremental J2 plane-stress return mapping, restoring plastic bending hinges, ductile fracture, and rigid-wall penalty/Coulomb contact. |

### Motors and actuators

The [motor analysis guide](motor-analysis.md) describes the native `motor`
report and nine individual studies. They share the Flexscript CAD library
across the CLI, MCP, live socket and desktop MRC panel. A valid computation
can return a failed or unverified engineering result.

### Vehicle dynamics

PuppyCAD also provides a [four-wheel dynamics solver](vehicle-dynamics.md)
in `src/vehicle/`. It couples the sprung body to four suspension mechanisms
and spinning wheels. OpenCar adds a compliant steering actuator driving
two [Ackermann steering links](vehicle-dynamics.md#ackermann-steering), two
torsion bars with independent lever angles, hardware contact, finite
tire patches and wheel brakes that can lock and release.
The same integrator drives the suspension viewer,
recorded clips, CLI studies and `cad_analyze`. It runs on the CPU and requires
an assembly with a `vehicleDynamics` profile.
In View mode, **Drive** runs a [slalom with a final braking zone](vehicle-dynamics.md#driving-the-slalom).
Manual, recorded and automatic controls all use the same solver.
The [column assist model](vehicle-dynamics.md#electric-power-steering)
integrates shaft twist, motor current and winding temperature. Compare
driver effort with a fixed wheel movement or supply `handTorqueNm` to
let road loads and motor assist determine wheel motion.

## CLI Usage

```sh
cad=workdir/flexscript/puppycad

# Mass properties now include surface area and exact 3x3 inertia tensor (when massComplete && located)
"$cad" --project Frame.pcad.ir query --mass

# Quick flags on query
"$cad" --project Frame.pcad.ir query --audit --fea --aero

# Coupled motor study with a standalone profile
"$cad" --project tests/fixtures/assembly.pcad analyze motor examples/motors/bench.json

# Other native simulations
"$cad" --project Frame.pcad.ir analyze shell_audit '{"targetWallMm":3}'
"$cad" --project Frame.pcad.ir analyze section_props '{"profile":"hollow_rect","widthMm":80,"heightMm":120,"wallMm":3,"material":"Aluminum 6061-T6"}'
"$cad" --project Frame.pcad.ir analyze beam_fea
"$cad" --project Frame.pcad.ir analyze size_opt '{"initWallMm":6,"minWallMm":2,"maxWallMm":8}'
"$cad" --project Frame.pcad.ir analyze solid_fea '{"boxMm":[160,40,40],"resolution":14,"loadForceN":-1000}'
"$cad" --project Frame.pcad.ir analyze topo_opt '{"boxMm":[120,40,60],"resolution":12,"volumeFraction":0.4,"outStl":"bracket.stl"}'
# Native RDNA4 (gfx1201) GPU CFD (auto-falls back to CPU when HSA/.hsaco unavailable)
"$cad" --project OpenCar-EV1.pcad.ir analyze aero '{"runCfd":true,"backend":"rdna","direction":[-1,0,0],"wallMode":"moving_ground","voxelMode":"surface_fill","nx":384,"ny":160,"nz":128,"steps":1800,"massKg":813.1,"batteryKwh":60,"speedKmh":100,"outSlice":"workdir/opencar-rdna-384.bin"}'
"$cad" --project Frame.pcad.ir analyze crash '{"target":"CrashCan_Front_L","wallMm":2.5,"strikerMassKg":150,"impactSpeedMs":8}'
"$cad" --project designs/opencar/Rolling-Chassis.pcad.ir analyze vehicle '{"study":"Speed bump","sampleMs":10}'

# 3D headless viewport overlays (CG crosshair + shell-audit / stress heatmaps via libEGL)
"$cad" --render Frame.pcad.ir workdir/opencar-frame-audit-cg.png --clean --studio --fit --cg-overlay --audit-overlay
"$cad" --render Frame.pcad.ir workdir/opencar-frame-stress-cg.png --clean --studio --fit --cg-overlay --stress-overlay
```

## Live RPC, MCP & Product Requirements

- **Live socket**: `{"cmd": "analyze", "kind": "...", ...}` or `query` flags `include_audit`, `include_fea`, `include_aero`, `include_section_props`.
- **MCP (`--mcp` and `mcp/puppycad_mcp.py`)**: `cad_analyze` tool with `{kind, spec}` plus `cad_query` flags above.
- **Product requirements (`--validate-requirements` / `check-requirements`)**: `structural` and `aero` rule types alongside `mass`, `mechanical`, `bomUsage`, `present`, `rotation`, and `electricSlide`.

## Native RDNA4 GPU CFD (`rdna-gfx1201`)

`flexscript build` compiles the four Flexscript GPU kernels (`lbm_init`, `lbm_step`,
`lbm_reduce`, `lbm_slice`) directly to AMDHSA ELF code objects in
`workdir/flexscript/kernels/lbm_*.hsaco` using `--target rdna-gfx1201`. At runtime,
`lib/hsa.flex` loads `/opt/rocm/lib/libhsa-runtime64.so.1` directly (zero HIP or
LLVM dependency; override kernel path with `PUPPYCAD_RDNA_DIR`).

`analyze aero` options when `"runCfd": true`:

- `backend`: `"auto"` (default; uses `rdna-gfx1201` if available, else CPU), `"rdna"`, or `"cpu"`.
- `direction`: wind vector (e.g. `[-1, 0, 0]` mirrors `+X`-facing vehicles nose-first into the inlet).
- `wallMode`: `"moving_ground"` (default on GPU; Ladd moving road belt), `"slip"`, or `"channel"`.
- `voxelMode`: `"surface_fill"` (default on GPU; conservative surface rasterization + 3D exterior BFS to seal hollow multi-part assemblies), or `"parity"`.
- `nx`, `ny`, `nz`, `steps`, `avgWindow`, `nuMinLb` (default `0.0015`), `groundClearanceMm` (default `0`, enforcing ≥ 2 fluid cells below the lowest solid voxel on moving ground; GPU caps: `768×384×256`, `10,000` steps; CPU caps: `64×40×40`, `400` steps).
- `outSlice`: optional path writing a compact `PCADLBM1` binary file containing XZ centerline, XY underbody, and XY mid-height `(ux, uy, uz, rho)` FP32 slices plus the `[Fx, Fy, Fz]` force history.

Extended result fields include `cfdBackend`, `converged`, `nx`, `ny`, `nz`, `steps`,
`voxelSizeMm`, `solidVoxels`, `voxFrontalAreaM2`, `elapsedMs`, `mlups`, and `reynoldsEff`.

## Verification

- SDK analytical suites: `libs/cad/tests/sim_linalg_mass.flex`, `sim_section_beam_opt.flex`, `sim_solid_topo.flex`, `sim_aero_lbm.flex`, `sim_explicit_crash.flex` (plus existing `geometry.flex`).
- PuppyCAD integration suite: `flexscript test tests/simulation.flex -v`.

## OpenCar Benchmarks (`Frame.pcad.ir` / `OpenCar-EV1.pcad.ir`)

- **Surface Area**: `34,860,068.18 mm²` (`34.86 m²`).
- **Shell Audit (`targetWallMm = 3`)**: `16` un-hollowed solid-slab candidates, **`106.36 kg` (`24.7%`) estimated savings** out of `430.78 kg` (led by `FrontBulkhead` `-37.21 kg`, `FrontSuspensionCradle` `-29.08 kg`, `RearSubframe` `-22.27 kg`, `RearHeaderBow` `-7.17 kg`, `RearPowerShelf` `-6.15 kg`).
- **Spaceframe Beam FEA**: converged (`14` nodes, `16` primary connected elements), torsional stiffness **`1,282.84 N·m/deg`**, max displacement `8.59 mm`, max stress `32.21 MPa`, min safety factor `8.57`.
- **Parametric Sizing Optimization**: `242.80 kg` → **`82.34 kg` (`-66.1%`)** in `8` iterations (`minSF = 12.79`).
- **Explicit Crash (`CrashCan_Front_L`, `2.5 mm` Al 6061-T6, `150 kg` at `8 m/s`)**: peak force **`268.21 kN`** (vs analytical squash `248 kN`), mean crush force **`113.09 kN`**, absorbed energy **`4,433.62 J`**, peak decel `202.93 g`, max intrusion **`30.49 mm`**, max plastic strain `0.1204`, `8` fractured elements, energy ratio `0.784` (`3,548` steps).
- **Aerodynamics + 3D LBM LES (`OpenCar-EV1.pcad.ir`, RX 9070 XT `rdna-gfx1201`)**:
  - `512×208×160` (`17.04M` cells, `26.2 mm` voxels, `2,400` steps, moving ground, nose-first `[-1,0,0]`, 1-voxel closing BFS): **`731 MLUPS` (`55.9 s`)**, exact `Af = 2.6378 m²` (`voxAf = 2.7975 m²`), `Cd = 1.226 ± 0.069`, `Cl = +0.466 ± 0.199`, `CdA = 3.235 m²`, `wake = 1.324`.
  - Apples-to-apples outer-envelope comparison (`384×160×128`, `1,800` steps, `groundClearanceMm = 175`, `727–733 MLUPS`, `19.4 s`/run):
    - Stage 0 (boxy): `Cd = 1.217 ± 0.040`, `Cl = +0.352 ± 0.091`, `CdA = 3.053 m²`
    - Stage 3 (aero box): `Cd = 0.951 (−21.8%)`, `Cl = +0.205 (−41.9%)`, `CdA = 2.222 m² (−27.2%)`
    - Stage 4 (aero pkg): `Cd = 0.827 ± 0.023 (−32.0%)`, `Cl = +0.117 ± 0.050 (−66.8%)`, `CdA = 1.793 m² (−41.3%)`
  - *(For low-Re lattice comparison, the previous single-threaded CPU run at `36×18×18`, `70` steps took minutes at `~210 mm` voxels; native RDNA4 runs >1,000× faster with crisp 26 mm resolution. Note that LBM `Cd` values at effective `Re_eff ~ 10³–10⁴` provide reliable relative `% ΔCd` / `% ΔCl` / wake physics rather than calibrated real-world `Re = 7.4×10⁶` `Cd`.)*
