# Export a textured model and its fitted collision

Grove can package a procedural design for editing in another Grove project or for rendering in Godot, Blender and other glTF tools. A fitted collision shell travels with the visual mesh. Grove understands the shell. Other software can read it as custom data.

## Try a doorway

In a fresh project, preview and apply these lines in **English**.

```text
Create a design named Portal sized (3, 3, 0.5) at (0, -3).
Add a body box named Piers to Portal at (-1.25, 1.25, 0) sized (0.5, 2.5, 0.5) repeat 2 times by (2.5, 0, 0).
Add a trim box named Lintel to Portal at (0, 2.75, 0) sized (3, 0.5, 0.5).
Add an accent ball named Seal to Portal at (0, 1.5, 0) sized (0.5, 0.5, 0.5).
Apply oak material to Portal with resolution 64 and tiles 3 and rotation 43.
Apply brass material to the trim of Portal with resolution 64 and metallic 0.7 and relief 0.65.
Apply steel material to part Seal of Portal with seed 15 and resolution 64 and roughness 0.5.
Use fitted collision for Portal at mid detail.
Exclude part Seal from collision on Portal.
```

Now enter `Export Portal as GLB with all detail levels.` Choose an unused ZIP filename such as `Doorway.zip`. The model has three visible materials. Only the two piers and the lintel block the path. The floating seal remains visible. Switching the rendering detail preserves the same collision shape.

The [material guide](COATING.md) explains how to change the finish of a single part or a whole collection. The [export guide](ASSET_EXPORT.md) lists the other selection commands and the command-line exporter. Earlier assets without material layers or fitted collision continue to use their original single-primitive GLB format. A legacy conditional finish shader still requires clearing before export.

## Which file should I use?

- **Keep editing in Grove** by placing the intact archive in the destination project's `imports` directory and entering `Import designs from Doorway.zip.` Use the same Grove build. Import checks the manifest, verifies each model's digest and regenerates the visual and physical data from the original recipes. It brings the design into the current zone. Review the original IDs and placements for conflicts. Gameplay links stay in their source world.
- **Use the art elsewhere** by extracting the ZIP and opening one file in `meshes/`. Each GLB is self-contained. Choose the file ending in `-high.glb` for full detail. The other files are independent variants. A renderer must set up automatic switching itself.
- **Share responsibly** by keeping track of imported texture credits in the manifest. Inspect `instances[].record` before distributing the archive. It can include authored text, project references, source maps and credits. A single extracted GLB does not carry the full recipe or rights record.

The ZIP holds up to 256 placements, up to 16 MiB per GLB, up to 16 MiB for `manifest.json` and up to 512 MiB total uncompressed. Reduce resolution or split a large selection into separate collections when needed. A recipe can refer to several independently textured parts, so its file size is not predictable from its triangle count alone.

## What a renderer receives

One mesh contains one triangle primitive per active material group at that detail level. Palette-only surfaces keep their original vertex colors. A coated surface has white vertex colors so its pigment is not tinted twice. Image resources are PNGs embedded directly in the GLB buffer. Matching images with the same role can share one texture in a model.

| glTF field | Interpretation |
| --- | --- |
| `baseColorTexture` | sRGB color |
| `normalTexture` | Linear tangent-space normal map, OpenGL +Y convention. The scale stores the authored relief. |
| `occlusionTexture` | Red channel of the packed linear map |
| `metallicRoughnessTexture` | Green for roughness and blue for metallic from the same packed map |
| `TEXCOORD_0` | UVs after local tiling and rotation, with repeat sampling |
| `TANGENT` | Normalized XYZ direction derived after UV transforms. W carries the handedness for the bitangent, computed as `cross(normal, tangent.xyz) * tangent.w`. |

The material parameters and maps travel with the surface. A viewer's lighting, color management, depth and shadow settings still affect the result. The model does not include Grove’s sky, lights, contact decal or runtime logic.

## Fitted collision in another engine

For a fitted prop, `nodes[0].extras.grove_collision` contains the following data. Every visual level carries the same physical shell.

| Key | Meaning |
| --- | --- |
| `version`, `mode` | `1`, `fitted` |
| `level` | Physical detail, 0 for far, 1 for mid or 2 for near |
| `positions` | Flat sequence of local XYZ coordinates, Y up, meters, origin at the visual mesh’s base center |
| `indices` | Flat sequence of zero-based triangle vertex indices |
| `winding` | `CCW`, counterclockwise front faces |

This is a Grove convention. Standard glTF viewers can ignore it and render a single visible mesh. Do not normalize the collision bounds independently, as excluded parts can leave intentional gaps. Apply the same placement, yaw and uniform scale to both. A Blender custom property preserves the original glTF coordinate system even though Blender displays a Z-up model.

Grove restores the fitted collider automatically when importing the archive. In a separate Godot project that includes the Grove scripts, after loading a trusted GLB with `GLTFDocument.generate_scene`, use the following adapter on its **Solid** mesh node. The helper validates the extra and reverses triangle winding for Godot. The concave mesh is meant for fixed scenery.

```gdscript
var shape = preload("res://addons/grove/asset_export.gd").fitted_shape(solid)
if shape:
    var body = StaticBody3D.new()
    var collider = CollisionShape3D.new()
    collider.shape = shape
    body.add_child(collider)
    solid.add_child(body)
```

## Verify the transfer

From the Grove project root, run the engine checks.

```sh
godot --headless --fixed-fps 60 --script tests/portable_export_test.gd
godot --headless --fixed-fps 60 --script tests/asset_export_test.gd
```

The portable test generates the doorway above, exports three GLBs, verifies embedded map bytes, transformed UVs, tangents and fitted triangles, then opens the far model in a fresh scene. Two rays hit the piers. The third travels through the visible seal and misses the collider.

For an independent check, run Blender on a trusted archive and supply a new report path.

```sh
blender --background --factory-startup --python-exit-code 3 -t 2 \
  --python docs/measurements/portable_blender.py -- \
  "/path/to/Doorway.zip" "/path/to/doorway-results.json"
```

The [Blender probe](measurements/portable_blender.py) checks all files in the package. It compares digests, dimensions and triangle counts, checks the imported texture nodes and color spaces, reconstructs tangent frames from UVs, and compares the collision custom properties to the original GLB data. Each appearance of a shared collider across visual levels counts separately in the report. These checks establish data transfer and geometric behavior. Visual approval and gameplay testing in the destination project remain separate.
