# Mesh detail by camera distance

Use levels of detail (LOD) on a [forged prop](FORGE.md) when many copies of a detailed shape are visible from far away. The setting belongs to the individual prop. Existing props keep a single mesh until you enable it.

Paste this into **Brief** and preview the result.

```text
Add a fluted urn named Vessel at (0, 0).
Give Vessel 64 sides. Give Vessel 12 flutes. Twist Vessel by 75 degrees.
Finish Vessel with weathered copper.
When restored is true finish Vessel with polished jade marble.
Give Vessel detail distances of 8 and 24 meters.
Add a goal named Restore: use Vessel. When Restore is complete set restored true.
```

Each camera measures the distance to the center of the mesh’s bounding box in world space. The urn remains one interaction target with the same box collider. Using it changes the [finish](FINISH.md) on all three meshes together.

| Camera distance | Sides per ring | Triangles drawn for the urn |
| --- | ---: | ---: |
| Through 8 m | 64 | 1,920 |
| Beyond 8 m through 24 m | 32 | 960 |
| Beyond 24 m | 16 | 480 |

## Adjust a prop

Select Vessel and try one of these edits in **English**.

| Instruction | Effect |
| --- | --- |
| `Set the LOD distances of it to 12.5 and 30 meters` | Keep fine detail visible from farther away. |
| `Reduce detail on Vessel at 5 m and 17 m` | Switch to simpler geometry earlier. |
| `Disable LOD for Vessel` | Restore full detail at every distance. Keep the original mesh, finish, goal and placement. |
| `Enable levels of detail for Vessel` | Enable switches at 10 m and 30 m. Existing custom distances are retained if LOD is already enabled. |

The optional `lod` field stores the two distances, for example `{"near":8,"far":24}`. Choose increasing values from 1 to 2,048 meters separated by at least 0.01 m. Resizing the prop leaves these values unchanged. If the silhouette visibly jumps while walking, move the switch farther out. Check the result from your game’s actual camera.

## Scope and cost

- Choose a stock or custom radial profile with 12–64 sides. Disable LOD before clearing the mesh, importing a GLB, attaching a [Godot scene](FORGE.md#show-a-godot-scene-on-a-prop) or reducing the side count below 12. Kit props, buildings, imported triangle meshes and Godot scenes do not use this setting.
- Grove revolves the same profile at half and quarter the original side count, rounded up with a minimum of four sides. It keeps ring heights, twist, dimensions, caps and UV mapping. A band drops the flutes if it has fewer than three sides per flute, which prevents a false pattern at lower detail.
- Godot’s native visibility ranges switch meshes without blending. The example draws 75% fewer urn triangles in the far band. Building all three meshes costs time and memory at mount. The example holds 3,360 triangles across the three variants. Identical recipes and tints can share the two reduced meshes while loaded.
- Draw calls for the object, material shading and physics still have a cost. Measure a representative scene before expecting a frame rate gain. This setting leaves world streaming and draw distance unchanged.

## Verify

From the Godot project directory, run both tests. The second needs a graphical display.

```sh
godot --headless --fixed-fps 60 --script tests/lod_test.gd
godot --resolution 480x320 --rendering-method gl_compatibility --fixed-fps 20 --script tests/lod_test.gd -- --render
```

The first test compiles the brief, checks edit validation, inspects generated triangle arrays and tangents, raycasts the collider, and switches the finish. The second also isolates the urn in a viewport and measures rendered object and triangle counts at nine camera positions. The test expects one visible mesh at each sample, including both exact thresholds, the next representable distances and the return trip.
