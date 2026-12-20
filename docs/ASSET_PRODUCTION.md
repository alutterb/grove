# Asset production · 05K

## What shipped

A collection is a group of regular Grove props. Apply a brief, then use names, prop IDs or the current selection to revise them. The same asset can serve as scenery or as an interactive object. Changing an ordinary prop's design retains its ID and links. The full editor can revise collections, while focused editing changes a single object. See the [commands and examples](ATELIER_ENGLISH.md).

| Family | Base forms | What varies |
| --- | --- | --- |
| Cabinets | Armoire, card catalogue, travel trunk and book cabinet | Feet, lid, trim, hardware, shelf contents, drawer layout and ornaments |
| Radios | Stereo portable, shortwave receiver, wave monitor and cathedral radio | Case, speaker face, antenna, meter, trim and control layout |
| Potted plants | Sunburst, lotus, orchid and palm | Stems, leaf shapes and growth angles, flowers and vessel detail |

The asset record holds its family, integer seed, dimensions, color palette, optional channel overrides, collection, slot and lock. Existing prop fields store placement, yaw, tint and level-of-detail thresholds. Rendering builds the shape at the requested detail, fits it to the recorded size, and generates normals, UVs, tangents and vertex colors. The renderer shares a cached mesh across copies while it remains resident. Object ID and lock state do not alter geometry. Different colors may require a different mesh resource.

The first production target is coherent stylized static objects. An object is built from authored rules, with no account, artist dataset or model weights required. Requests outside the supported vocabulary need another generator, an original GLB or changes to the underlying design. The library shows the base mesh and tint under inspection lighting. Use the scene to inspect surface shaders, placement and sight lines. Review the box collision shape before using a prop as a major obstacle.

## What was tested

| Verification | Observation |
| --- | --- |
| [Exhaustive count](measurements/05K-census.json) | The dry generator evaluated 65,536 seeds per family, three detail levels per seed. All stayed under 8,192 triangles and decreased in cost with distance. Maximum high detail was 6,708. |
| [Geometry and pages](measurements/05K-scale.json) | 1,536 placements in 24 collections used 384 sampled recipes. All 1,152 sampled meshes matched after reopening. Empty triangles, nonfinite attributes and incorrect bounds fail the trial. All 3,456 duplicate requests shared live resources. |
| [Distant geometry](ATELIER_SCALE.md) | Across one copy of each sampled design, triangle totals were 1,549,362 near, 633,168 mid and 259,700 far. The 83.24% reduction concerns triangles, with no claim about frame rate or GPU memory. |
| [Artist controls](measurements/05K-studio.json) | A recorded Godot test covered previews, search, object edits, locks, changing eleven of twelve members, undo, redo and reopening. |
| [Game pack](measurements/05K-gallery.json) | The example was compiled from 17 English instructions and loaded in a separate game process. Each of 12 props had three visual meshes with matching bounds and a single collider. |
| [Model exchange](measurements/05K-exchange.json) | Each of the 36 example GLBs and 754 distinct GLBs from a larger 256-placement trial was imported independently in Godot and Blender 4.3.2. Fourteen redundant far meshes were shared. The ZIP manifest records the mapping. |

The 384 sampled geometry hashes refer to different vertex positions. Similar designs may look interchangeable from a normal camera distance. The exhaustive count visits family and seed combinations without rendering them. The asset trial does not qualify the visual variety of all generated props, production material maps, hand-fitted collision, animated assets or sustained rendering on target hardware.

## Reproduce on a copy

Open a shell at the Godot project root. The two generated archives and the output folder must be new. The gallery capture requires a display. Omit `--render` to build only the scene and game pack.

```sh
godot --headless --script docs/measurements/atelier_census.gd
godot --headless --fixed-fps 60 --script docs/measurements/atelier_scale.gd
mkdir ../collection-trial
godot --rendering-method gl_compatibility --resolution 740x740 --fixed-fps 60 --script docs/measurements/atelier_gallery.gd -- "$PWD/../collection-trial" --render
project="$PWD"
(cd ../collection-trial && godot --headless --fixed-fps 60 --main-pack Studio-Twelve.pck --script "$project/docs/measurements/atelier_pack.gd")
godot --headless --script tools/export_assets.gd -- "$PWD/../collection-trial/Studio-Twelve.json" "$PWD/../twelve.zip" "Export all assets as GLB with all detail levels."
godot --headless --script docs/measurements/atelier_bulk.gd -- "$PWD/../large-set.zip"
godot --headless --script docs/measurements/atelier_copy.gd -- "$PWD/docs/Grove-Progress.html"
```

Launch the pack check from the separate output directory. Godot can resolve files in the working directory in addition to packed content. Launching the check from the source tree would expose the editor files and invalidate the isolation test.

To check either ZIP outside Godot, extract it to its own empty folder. Run the following in that folder, replacing the final argument with the absolute path to the included [Blender check](measurements/atelier_blender.py).

```sh
blender -b --factory-startup --python-exit-code 1 -P /path/to/GroveGodot/docs/measurements/atelier_blender.py
```

The [tracker](Grove-Progress.html#artwork) embeds the actual GLBs in compressed form. It uses live WebGL when available and Godot renderings elsewhere. Each individual prompt recreates the object at the origin without group membership. Copy the full brief to reproduce the layout and slot assignments.

## Reading the tracker

05K adds G14 for production-scale art and G15 for long campaign consistency. They extend the earlier modeling and quest tests. Earlier acceptance records remain in place. The 05K test total combines the current engine run with current rendering, memory, pack compatibility, Git worker and asset studies. Archived records from 05J remain labeled and excluded from the count. Regenerating with `python3 tools/progress.py` checks the stored evidence and creates the HTML and Markdown views. Run the experiments again to collect fresh measurements.
