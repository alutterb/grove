# Take a collection into Blender or another 3D editor

In Grove’s **English** editor, create a collection and apply the preview.

```text
Create 4 radios named Echo in 2 columns at (-3, -3) spaced 2 meters apart with seed 40 and lagoon palette.
```

Enter one export request in **English** and preview it. Choose an unused ZIP filename in the dialog. The command chooses the models and detail levels. The file dialog chooses the destination. No new game revision is created.

| English request | Selection |
| --- | --- |
| `Export the Echo collection as GLB.` | Every remaining member of Echo at full detail |
| `Export Echo 2 as GLB.` | One prop by its current name |
| `Export props.echo_2 as GLB.` | One exact prop ID, useful if two names match |
| `Export it as GLB.` | The selected prop |
| `Export all assets as GLB with all detail levels.` | Every Atelier prop in the saved project, at high, mid and low detail |

Append `with all detail levels` to any of the single or collection commands to receive all three meshes. Each export accepts up to 256 placements. For larger libraries, export collections separately. A design lock protects the recipe during edits and still allows export.

Extract the ZIP. In Blender, choose **File → Import → glTF 2.0** and open a file in `meshes/`. In Godot, place the GLB in a project folder and instance its imported scene. Import one level per object unless you intend to configure distance switching. Many viewers use a white material if their vertex-color display is disabled.

## What travels with the model

Each binary glTF 2.0 file carries a single solid mesh in meters, centered on the base, with Y up. It has outward-facing triangles, normals, UVs, per-vertex colors including any object tint, and the original metallic and roughness factors. A prop’s mesh dimensions are baked into the coordinates. Its scene position, yaw and overall scale are stored separately.

The exporter handles generated cabinets, radios and potted plants. An attached Grove finish shader stops the export with an explanation. For the base colors, clear the finish on a copy of the project. Collision shapes, terrain placement, contact decals, interactions, automatic detail switching and gameplay are local to Grove. For the complete game, build a playable pack. Use the original project to keep editing the recipes. Grove’s [static mesh reader](FORGE.md) supports solid material colors and does not restore the per-vertex palette or the original procedural controls from a GLB.

## Read the archive

At the root, `manifest.json` uses format `grove.atelier/1`.

- `levels` lists the requested meshes in order. Level 2 is high, 1 is mid and 0 is low.
- `instances` has one entry per selected prop. Its `files` references match that level order. Each entry contains the original ID, name, zone, X/Z position, yaw in degrees, uniform scale and full `record`, including the recipe in `record.mesh`. Inspect the records for project text and references before sharing the archive.
- `files` lists unique GLBs. Each has a relative path, byte count, SHA-256 digest, triangle count, detail level, family, form, tint and representative geometry recipe. Two placements can reference the same file even when their seeds differ, especially at distance. Use the instance record for the precise source settings.

The export builds a temporary archive, reads each GLB back from the ZIP, checks its digest, loads it in Godot’s glTF reader and verifies dimensions, triangle count and attribute coverage. It checks the destination again before publishing. Choose a fresh filename for each export and avoid concurrent writers to the same path.

## Run from the command line

From the project directory with a saved Atelier world and an existing output directory, run the following with your own paths.

```sh
godot --headless --script tools/export_assets.gd -- \
  "/path/to/game.json" "/path/to/models.zip" \
  "Export all assets as GLB with all detail levels."
```

The command-line tool has no selected object. Use an explicit name, ID, collection or all assets. Run `godot --headless --script tests/asset_export_test.gd` to exercise selection, shared assets, archive integrity, geometry, glTF readback, invalid inputs and the 256-placement boundary.

## Repeat the scale trial

In a fresh project, apply these four requests, one per line.

```text
Create 64 plants named Study0 in 8 columns at (-24, -24) spaced 2 meters apart with seed 0 and lagoon palette.
Create 64 radios named Study1 in 8 columns at (1, -24) spaced 2 meters apart with seed 64 and lagoon palette.
Create 64 cabinets named Study2 in 8 columns at (-24, 1) spaced 2 meters apart with seed 128 and lagoon palette.
Create 64 plants named Study3 in 8 columns at (1, 1) spaced 2 meters apart with seed 192 and lagoon palette.
```

Export all assets with all detail levels. On the Godot 4.8 Linux trial, 256 placements referenced 256 high, 256 mid and 242 low meshes. Fourteen low-detail radio references reused identical files. The 754 GLBs contained 1,689,642 triangles across all unique files combined. These counts measure export and interoperability. They do not establish a frame-rate budget or certify that a human art director would approve every model.

### Check the files in Blender

Blender 4.3.2 independently opened all 754 files in the scale trial. To repeat this on a newly exported archive, extract it into a fresh folder, save the following as `verify.py` beside `manifest.json`, and run `blender --background --factory-startup --python-exit-code 3 -t 2 --python verify.py` in that folder. This check starts a fresh empty scene for each model. Run it in a separate background process so your editing session stays intact.

```python
import bpy
import json
import math
from pathlib import Path

assert bpy.app.background
manifest = json.loads(Path("manifest.json").read_text(encoding="utf-8"))
completed = 0
for entry in manifest["files"]:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    path = Path(entry["path"]).resolve()
    assert path.parent == Path("meshes").resolve()
    assert bpy.ops.import_scene.gltf(filepath=str(path)) == {"FINISHED"}
    obj = next(iter(bpy.context.scene.objects))
    assert obj.type == "MESH" and len(obj.data.polygons) == entry["triangles"]
    assert len(obj.data.uv_layers) == len(obj.data.color_attributes) == 1
    obj.data.calc_loop_triangles()
    for tri in obj.data.loop_triangles:
        assert tri.area > 0
        assert all(math.isfinite(x) for x in tri.normal)
    completed += 1
print("Verified GLBs", completed)
```
