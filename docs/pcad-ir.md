# PCAD text IR for Git

Use **Save → Save as text IR (.pcad.ir)** to make an editable copy of an
existing project. Open the copy directly in PuppyCAD and save with **Ctrl+S**.
You can also start a new drawing with `./run.sh bracket.pcad.ir`. New `.pcad`
files still use the binary format.

The text represents the design tree stored in the binary `IR01` chunk.
It includes sketches, solids, assembly instances, connections, motion controls,
electronics, the BOM and saved checkpoints. The binary string pool, offsets,
checksums and optional `MESH` display cache stay out of Git. Imported geometry
that defines a part stays in the design.

## Try it

From the repository root, build once and convert a file.

```sh
./build.sh build
cad=workdir/flexscript/puppycad
"$cad" --ir tests/fixtures/assembly.pcad workdir/arm.pcad.ir
"$cad" --project workdir/arm.pcad.ir check-requirements examples/arm.requirements.json
"$cad" --pack workdir/arm.pcad.ir workdir/arm.pcad
```

Open the [arm example](../examples/arm.pcad.ir) in a text editor. Changing the
servo's home angle from 30° to 15° gives this diff.

```diff
           id "servo-elbow" {
             type = "servo"
             mateId = "mate-elbow"
-            homeDeg = 30
+            homeDeg = 15
```

If you have the optional [local designs checkout](../README.md#local-designs),
open the OpenCar text project directly.

```sh
"$cad" --view-mode designs/opencar/OpenCar-EV1.pcad.ir
```

Search for `name "Front left window" {` to find `travelMs` for that window.
A manual edit changes just that field. Saving edits through PuppyCAD also
increments the document revision. A material change can update both material
and color. Adding a checkpoint deliberately saves a snapshot of the design.

## Review and merge

PuppyCAD ignores both `workdir/` and `designs/`. Keep generated binaries and
exports in `workdir/`. Review and stage changes to a design inside its own
Git checkout. For example, after editing the car, run

```sh
git -C designs diff -- opencar/OpenCar-EV1.pcad.ir
git -C designs add -- opencar/OpenCar-EV1.pcad.ir
```

Keep project requirements alongside the source. When converting an existing
binary, choose a new destination. Repeating the conversion to the same path
replaces the text file.

PuppyCAD preserves array and object order. Reordering features can change
geometry, so keep the original sequence when resolving conflicts.

Ordinary Git diffs and three-way merges work without a plugin. To include
the nearest ID or name in diff hunk headers, add `*.pcad.ir text eol=lf diff=pcadir`
to the design repository's [.gitattributes](../.gitattributes) and run the
following inside that repository once per clone.

```sh
git config --local diff.pcadir.xfuncname '^[[:space:]]*((id|name) .+ \{)$'
```

After a merge, check both the syntax and the design. A clean merge can still
make a mate invalid or cause interference. These commands check the example
without editing it.

```sh
"$cad" --ir examples/arm.pcad.ir | diff -u examples/arm.pcad.ir -
"$cad" --project examples/arm.pcad.ir check-requirements examples/arm.requirements.json
```

For repositories that already track binary files, `--ir INPUT` writes clean
text to stdout. You can use it with Git's `textconv`. For example, assign
`*.pcad diff=pcad` in `.git/info/attributes` and configure the local driver
with `git config --local diff.pcad.textconv 'workdir/flexscript/puppycad --ir'`.
This gives binary files a readable diff. Use `.pcad.ir` for text merges.

## How to read and write a file

- `pcad-ir 1 {` opens the document. Its final `}` makes a truncated file detectable.
  The text format version is separate from the design schema's `version` or `schema_version`.
- A field is `key = value`. Ordinary keys use ASCII letters, digits, underscores
  and hyphens, starting with a letter or underscore. Quote other keys as JSON strings.
- Objects use braces and arrays use brackets. Expanded blocks have one entry per
  line and no trailing commas. Adding a record leaves its neighbors untouched.
- In an array, `id "part-base" {` opens an object with `id = "part-base"` as
  its first field. The same shorthand works for `name`. The label is real data.
- Strings, numbers, booleans, null and inline containers use JSON syntax.
  Short numeric vectors and coordinates stay together. Inside expanded arrays,
  whitespace-separated numbers denote consecutive entries. Long flat triangle
  arrays have three indices per line.
- Write UTF-8. The reader accepts blank lines, spaces, tabs, LF and CRLF.
  The writer uses two spaces per level, LF and a final newline. If normal
  indentation would overflow the 32 MiB file limit, the writer retries with
  just two leading spaces on each vertex and triangle row of faceted bodies.
  The coordinate tokens, triangle triples and file limit stay the same. Comments are
  unsupported. Duplicate keys, invalid literals, mismatched blocks and unmerged
  Git markers produce line-numbered errors before a destination is replaced.

`--ir` accepts binary PCAD, JSON and text IR. Use it to normalize text after
hand editing. `--unpack INPUT OUTPUT.pcad.ir` also writes text IR.
`--dump INPUT` prints compact JSON and `--inspect INPUT` reports the format.
`--pack` builds a fresh binary container without a GPU cache. Compare the
documents with `--dump` when a cached binary differs after repacking.

The editor, `--project`, `--import-step`, `--render`, `--simulate` and `--export`
use the same design data. For agents, `cad_export` accepts `"mode": "ir"`.
`cad_status` and `--project FILE status` report `"format": "pcad-ir"`.
In the browser, open a `.pcad.ir` project and use **Download** to keep its text format.

Text takes more space than the binary, especially for imported geometry.
The native file buffer accepts files smaller than 32 MiB. The editor's compact
JSON representation and normal command responses must fit below 8 MiB.
The CAD JSON reader supports nesting up to 32 levels.
