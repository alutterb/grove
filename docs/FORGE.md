# Sculpt a prop and import a model

## Generate a shape

In **English**, paste one instruction per line and preview. **Brief** also accepts the same instructions separated by periods. Coordinates are in meters.

```text
Add a blue twisted spire named Prism at (2, -3)
Add a box named Dial at (-2, 2)
Shape Dial into a fluted vase
Set the mesh size of Dial to (1.2, 2, 1.2)
Give Dial 32 sides
Twist Dial by 45 degrees
Add a goal named Align: use Dial
```

Select Dial. The following edits build a new silhouette without changing the prop ID, placement, material or linked goal. Preview and inspect the changed collider by playing the scene. **Undo** restores the previous revision.

```text
Set the profile of it to (0.5, 0), (1, 0.4), (0.2, 1)
Give it 6 flutes
Resize it to 3 by 4 by 2 meters
```

Each point is `(radius, height)` as proportions of the profile. The generator revolves this path, interpolates extra rings for twist, fits the actual vertices to the requested dimensions, and produces UVs, face normals and tangents. A box collider, the navigation footprint and the streaming bounds all follow the new size and the prop’s existing scale. The proportions define the silhouette. The dimensions set its final unscaled size.

| Edit | Meaning |
| --- | --- |
| `Shape it into a bell` | Replace the mesh with a fresh recipe. Other presets include vase, urn, bottle, bowl, beacon, column, spire, crystal, lantern and pawn. A chess piece uses the pawn preset. |
| `Add a fluted column named North at (3, 1)` | Create a prop directly. Colors and the words `fluted` and `twisted` are optional. A plain `Add a lantern` still creates Grove’s original light. |
| `Set the profile of it to (0.7, 0), (1, 1)` | Specify 2–24 points, radii 0.03–1, strictly increasing heights starting at 0 and ending at 1. |
| `Set the mesh size of it to (1, 2, 1)` | Width, height and depth each range from 0.1 to 12 m before overall prop scaling. |
| `Give it 48 sides` | Use 3–64 sides per ring. |
| `Give it 8 flutes` | Use 0–16 flutes and at least three sides per flute. Set sides first when increasing detail. |
| `Twist it by -120 degrees` | Set the total twist from base to top, between −360° and 360°. Setting 0 straightens the rings. |
| `Clear the mesh of it` | Restore the underlying prop, a box for directly generated shapes. This clears imported geometry and its attribution from this instance. |

The offline grammar supports solid radial meshes, including author-defined profiles. Open vessels, walkable interiors, arbitrary topology and facial or skeletal modeling use other workflows. A dark cap suggests the opening of a vessel. All forged props use a single solid box, so a player cannot walk through a hole in an ornament. Existing pickups, portals and bridges keep their specialized collision behavior and cannot receive a replacement mesh.

## Import a static GLB

1. Select an ordinary prop in the editor. Choose **Import GLB on selection…**. Pick a local `.glb` and enter its creator and your basis for using it in 3–240 characters. The resulting world and game pack include that text.
2. Review the silhouette, dimensions, triangle count and source fingerprint. The importer keeps the selected prop’s tint. Use `Color it white` for the source’s solid colors. Remove an existing finish first if it obscures them.
3. Apply, then try `Resize it to 1 by 2 by 1 meters`. A GLB has fixed topology. To change its rings, first replace it with a procedural shape. To receive changes to the original file, explicitly import it again.

Try the included [Armillary sample](../examples/assets/README.md) with `Add an armillary named Orrery at (0, 3)` or `Attach the example armillary to Dial`. Other local files require a file selection so descriptions cannot read arbitrary paths.

### Prepare the file

In Blender, join the intended static parts into one mesh, export just that mesh as GLB 2.0, keep its UVs, and disable animation, cameras, lights and compression. Use a single scene with one root mesh node. Each material group must be a triangle list. The reader accepts indexed or non-indexed data, float32 positions, optional float32 UV0 and unsigned 8-, 16- or 32-bit indices. Missing UVs use per-triangle fallback coordinates. One static matrix or translation, rotation and scale is supported, including mirrored transforms.

- Limits are 8 MiB per GLB, 1 MiB for its JSON manifest, 64 primitive groups, 24,576 source vertices and 8,192 triangles. Embedded geometry on every instance counts toward the 16 MiB flat file limit or 128 MiB [partitioned revision budget](PARTITION_STORE.md). Each page has a hard 16 MiB limit.
- External references, extensions, extra scenes, hierarchy, morphs, skins, sparse data and animation are rejected. The reader uses only embedded geometry and solid base color factors. It skips images, authored normals, material textures and shader effects. Apply a Grove finish for procedural material maps.
- Geometry must span all three axes. Out-of-range dimensions are rescaled uniformly where possible. Very flat models, degenerate triangles, out-of-range indices, incorrect data lengths and nonfinite coordinates are rejected. Ground placement is centered on the base of the fitted bounds.

### What travels with the game

The prop stores attributed, normalized triangle corners and color groups in its `mesh` field. The source path stays out of the world. A SHA-256 fingerprint identifies the selected file. A second digest covers the embedded geometry, palette, source fingerprint and credit. Resizing keeps the receipt valid. These integrity checks catch accidental changes. They cannot establish ownership, authenticate a creator or verify a license. Keep your original asset and permission records separately.

## Show a Godot scene on a prop

You can build a prop's look in Godot's own editor and ship it in the game. Grove keeps the prop's ID, placement, collision box, interactions and gameplay. Godot keeps the scene's meshes, materials and child nodes.

1. Build the art as a `.tscn` in this project, for example `res://art/lamp.tscn`. Use `Node3D` and `MeshInstance3D` nodes with meshes and standard materials made in the Inspector.
2. Select an ordinary prop in Grove and choose **Use Godot scene on selection…**. Pick the `.tscn`. Grove checks it, saves an exact copy in `res://world/assets/<sha256>.tscn` and opens the usual Preview and Apply review. The review shows the triangle count and the measured box, and it reports any zone budget the scene would exceed.
3. Apply. The game, Stage and the Godot zone view load the saved copy. The prop's collision and navigation use the measured box, standing on the floor at the center of the art. `Resize it to 1 by 2 by 1 meters` stretches the art to the new box, as it does for an imported GLB.

Keep editing the source scene in Godot. Your edits reach the game only when you switch to the Grove or 3D screen, switch scene tabs, save or run. Apart from **Sync Godot**, which takes only placement edits, these are the same moments at which Grove takes your edits in the [Godot zone view](ROOMS.md), and Grove brings in the art first, so the rebuilt view shows it. At that moment Grove checks every changed source scene and saves a new copy for each scene that passes. Every prop that used the old copy moves to the new one, all as one Grove undo entry. A prop you resized keeps its stretch on the new box. A scene that fails a check or a budget keeps its approved copy, a note explains why, and Grove cancels the run until you fix the scene. A run that Grove cancels names every reason in one message, for art and for zone view edits. While a Grove review or request is open, Grove leaves the edits for the next switch, save or run, and cancels a run you start. In focused mode, runs use the approved art, and Grove takes edited scenes at the first switch, save or run after you leave focused mode. Grove reads the scene file as you last saved it. Godot calls Grove just before it writes a scene to disk, so a Ctrl+S on the art scene itself takes effect at the next switch or run.

Grove never rewrites or deletes a saved copy. Undo, history and backup restore bring back the old record, and the old record still points at its own copy, so the art you approved returns with it and stays until your next edit to the source scene. If you restart the editor before that edit, Grove takes the source scene's version at the first switch, save or run. Backups carry a copy of each saved scene they use, up to 128 MiB in all, and a restore puts back any copy that went missing. A missing or changed copy shows no art in the game and stops a pack build. A moved or deleted source scene leaves the approved copy in use.

### What a scene may contain

Godot runs code from any script a scene refers to as soon as it loads the scene. So Grove reads the file as text first and refuses it before Godot parses it if it contains:

- a reference to another file, including PNG textures, imported meshes and other scenes, or an inline `Object(...)` or `Resource(...)` value;
- an embedded resource other than `StandardMaterial3D`, `ORMMaterial3D`, `ArrayMesh`, `BoxMesh`, `CapsuleMesh`, `CylinderMesh`, `PlaneMesh`, `PrismMesh`, `QuadMesh`, `SphereMesh`, `TorusMesh`, `Image` or `ImageTexture`, which rules out scripts, shaders, sounds and collision shapes.

After Godot loads the copy, Grove checks Godot's own record of the scene and refuses:

- any node other than `Node3D` or `MeshInstance3D`, including lights, physics bodies, sounds and particles;
- scripts, instanced scenes and signal connections.

Grove refuses a scene with no mesh, more than 8,192 triangles, more than 8 MiB or a side longer than 12 m. A side shorter than 0.1 m counts as 0.1 m. A scene cannot take a shader finish or distance detail, because Godot owns its materials. Grove runs the same checks when you attach a scene, each time Stage or the game loads one, and when it builds a pack. Prompts and model requests see the prop's mesh record without its source path.

Run `godot --headless --fixed-fps 60 --script tests/scene_art_test.gd` to exercise the refusals, pinning, re-pinning, budgets, Stage and runtime mounting, recovery and the exported pack.

Run `godot --headless --fixed-fps 60 --script tests/forge_test.gd` to exercise the presets, editable profiles, navigation, GLB bounds, color groups, malformed inputs, source-independent reload and the supplied Blender asset.
