# Hybrid CAD compute

Native PuppyCAD starts in automatic mode. Small edits and most short CLI
commands stay on the CPU. Repeated work in an editor session can pay for
opening the GPU. The native backend currently targets the first visible
AMD HSA GPU on Linux x86-64 and requires `gfx1201`. It has been exercised
on a Radeon RX 9070 XT. A CPU-only machine can build and run PuppyCAD.
The web build uses portable CPU geometry with its existing viewport renderer.

## Development and release builds

`flexscript build` (`./build.sh build`) uses the pinned Flexscript register IR pipeline.
`flexscript build --target release` (`./build.sh release`) runs the whole-program `linux-cxx` target followed
by Clang at `-O3` with fast math and floating-point contraction disabled.
Both produce `workdir/flexscript/puppycad` from the same Flexscript code
and ship the same geometry and fluid simulation kernels. The release build needs a C++17
compiler on Linux x86-64. `CXX` defaults to `clang++`.
The [project manifest](../flexscript.json) lists the six CAD and four fluid
kernels. `flexscript build --target kernels` builds just those objects and
copies the print checker. Compiling these objects does not require a GPU.

For the launcher or the test suite, keep release mode explicit.

```sh
./run.sh --release drawing.pcad
./run.sh --release --export drawing.pcad output.stl
FLEXSCRIPT_BUILD_TARGET=release flexscript test
PUPPYCAD_NATIVE_PIPELINE=linux-cxx ./build.sh test
```

The first release compile can take several minutes. Later invocations
regenerate the intermediate and check the preprocessed source, compiler
version, target, flags and executable digest before reusing a build.
Removing `workdir/flexscript/puppycad.release` forces recompilation.
Running the regular development build replaces the executable.

The [selected SDK](flexscript-native.md#build-and-run) supplies the native
IR and `linux-cxx` backends. Both support the full editor call table.
For the smaller direct build use `FLEXSCRIPT_NATIVE_PIPELINE=direct flexscript build`
or `PUPPYCAD_NATIVE_PIPELINE=direct ./build.sh build`.
The compiler defaults to IR for native builds, including when a test runs
the launcher. The browser build uses WebAssembly.

## Check the local installation

From the checkout root, build and ask which kernels can load.

```sh
./build.sh build
app=workdir/flexscript/puppycad
"$app" --compute-info
```

Look for `"device":"gfx1201"` and six true flags under `available`.
The probe loads code objects in this process only. The next command starts
a fresh session. To see which kernels a real operation used, put the global
options **before** the project or command.

```sh
"$app" --compute gpu --compute-stats --project examples/solid-tools.pcad.ir \
    slice --part part-sheet --layer 5 --all-layers
"$app" --compute auto --compute-stats --project examples/solid-tools.pcad.ir query --mrc
"$app" --compute cpu --export examples/solid-tools.pcad.ir workdir/solid-tools.stl
```

The slice command runs the local simulation. It sends nothing to a printer.
The export writes a separate STL per part for this multipart example.

| Option | Behavior |
| --- | --- |
| `--compute auto` | Default. Use minimum batch sizes and a startup cost estimate. A small or cold job can report zero GPU work. |
| `--compute cpu` | Disable geometry offload and skip HSA initialization. |
| `--compute gpu` | Try every supported batch on the GPU, including small jobs. Unavailable work runs on the CPU. |
| `--compute-stats` | Print a final JSON object to stderr. Normal results still go to stdout. |
| `--compute-info` | Probe the current mode and print availability and counters to stdout. |

Check `gpu_kernels`, `gpu_jobs`, `cpu_jobs` and `fallbacks`. A fallback is
a failed GPU attempt. A CPU choice by the scheduler is ordinary operation.
The optional `last_fallback` field explains the last unavailable job. An
absent `device` in automatic mode may simply mean the program has yet to
open the runtime. Counts refer to batches, so even a fully offloaded set
of batches still includes CPU work.

## CPU parallelism

A native session can use up to ten CPU lanes including the caller, even
with `--compute cpu`. Workers start on demand, follow CPU affinity and
retire after about two idle seconds. A one-CPU affinity mask keeps the
host work serial. Web and restricted builds use the portable kernels.
The counters describe batches that could be sent to a device. Index
construction and contour tracing can use workers without adding a GPU
job or a fallback.

Automatic mode can test paired edges for dense bends and twists on a
single CPU. For repeated edits it can send just the face normals to
the GPU while the CPU checks the edges. This avoids starting the GPU
for short sessions. With six or more lanes, a cold session combines
normal checks and face generation on the host and keeps gyroid sampling
up to 65,536 points and cell
classification up to 65,536 cells on the host. This avoids starting a
device during repeated medium-sized edits. Use `--compute gpu` to
exercise a particular device kernel. A speed comparison
should report the actual route, first execution and repeat timings.

## Work split

- The gyroid and cell kernels sample and classify implicit surfaces.
  The clipped gyroid uses signed samples and two masks per cell. Earlier
  kernel versions trigger a CPU retry for unsupported batches. The CPU
  interpolates crossings, closes the box faces and builds the indexed,
  oriented surface.
- The warp kernel maps vertices and midpoints for adaptive twists and
  bends. It can reuse a quarter-turn trigonometric table. The CPU
  chooses subdivisions and verifies the resulting surface.
- The normals kernel calculates face normals while the host checks
  topology. A CPU choice can compute normals in the face-writing pass.
- The pairs kernel rejects disjoint bounding boxes for mechanical rule
  checks and sampled assembly poses. For four or more poses of 64 or
  more boxes, automatic mode prefers a CPU sweep if four lanes are
  available or the first pose has ordered endpoints on a suitable axis.
  Each pose is checked independently. Repeated widths allow one sort
  to cover both ends. An explicit GPU run can use a smaller launch grid
  for 512 or more boxes after the kernel confirms support. The CPU
  evaluates the remaining candidates. Discrete samples can miss
  collisions between poses.
- The slices kernel selects faces for contours and skin across a batch
  of layer planes. The CPU still generates paths and supports. Use
  `--all-layers` to exercise this path.

Small Boolean operations, physics and viewport rendering keep their
existing implementations. Geometry budgets and tolerances stay the
same in every mode. A GPU preference can increase first-build latency.

## Build and regression checks

The native build compiles six Flexscript kernels offline into
`workdir/flexscript/cad-kernels/*-v1-gfx1201.hsaco`. Copy the directory
next to the executable for deployment. The loader looks beside the
resolved executable, independently of the project and working directory.
Use only trusted build outputs. Missing files allow CPU fallback.
The runtime loads `libhsa-runtime64.so.1` on demand.

The shared source lives in Flexscript's `libs/cad` and `lib/hsa.flex`.
Use `flexscript --print-sdk` to locate the installed SDK and its kernel sources.
The editor uses the [application compiler](flexscript-native.md#build-and-run)
and installs six geometry kernels under `cad-kernels/` and four fluid
simulation kernels under `kernels/`. The SDK provides CPU fallback, GPU
dispatch and the browser's CPU-only implementation.

```sh
./build.sh test tests/compute.flex -v
PUPPYCAD_TEST_GPU=1 ./build.sh test tests/compute.flex -v
```

The first invocation exercises the CLI and missing-kernel fallback.
The second requires a working GPU and compares MRC, all-layer slice
output and binary STL files against CPU results. The Flexscript source
checkout includes `libs/cad/hybrid.md`, `scripts/test-cad-hybrid.flex`
and `scripts/bench-cad-hybrid.flex` for direct use of the library.
