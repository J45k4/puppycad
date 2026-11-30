# Native Flexscript CAD migration goal

Migrate PuppyCAD on the `flexscript` branch to a native CAD editor using
Flexscript's GUI and renderer. PuppyCAD opens one `.pcad` file per window
and provides assembly, part, and sketch workspaces.

Put the headless CAD implementation in Flexscript's `libs/cad/`. The library
covers document loading and saving, sketch geometry and constraint solving,
solid features, assemblies and mates, and manufacturing exports. PuppyCAD
uses that library for editing and evaluation. Biscuit uses the same library
for its existing CAD features in checked programs and frozen project builds.
Preserve existing documents, Biscuit import paths, and pinned build behavior.

The migration is complete when headless native window tests verify editing,
saving, reopening, and exporting representative drawings, and Biscuit's
ordinary check and build workflows verify compatibility against the
[migration plan](docs/flexscript-migration.md). The plan records the milestones
and their acceptance checks.

WASM rendering and embedding the interactive editor in Biscuit are a later
milestone.
