# Assemble a collection and revise one part

This trial starts with six plain-English designs. It varies dimensions of named parts, makes two placements of each variant, then changes the blades on one collection. Its test world is separate from the saved project.

## Try a smaller batch

Use a spare blank project. In **English**, paste [Orbit](../addons/grove/patterns/orbit.txt), then preview and apply. Orbit is a tabletop fan assembled from named shapes. Some dimensions vary with the seed. This command creates four variants, numbered 1 through 4.

```text
Create 4 copies of Orbit named Stars at (-9, 6) in 4 columns spaced 6 meters with seed 8.
```

Preview and apply that step. Keep Stars 2's original colors while switching the fan blades on the other three copies to the light color channel.

```text
Lock the design of Stars 2.
Set the channel of part Blades of the Stars collection to light.
```

Apply, select Stars 3 and try `Move part Blades of it by (0, 0.08, 0).` Compare it with Stars 1. The edit changes the local Y coordinate of the first blade before its circular array is generated and the finished prop is fitted to the requested size. Undo to return to the recolored collection.

## Run the scale trial

From the directory containing `project.godot`, run the [headless probe](measurements/assembly_scale.gd) with Godot 4.8.

```sh
godot --headless --fixed-fps 60 --script docs/measurements/assembly_scale.gd
```

The last line begins with `ASSEMBLY_SCALE` and contains JSON. The probe uses [shared mesh checks](measurements/atelier_scale.gd) and records the hashes of those checks and all six source texts. It opens and edits a temporary partitioned world and checks that the active game file is unchanged.

| Original design | First collection | Second placement |
| --- | --- | --- |
| [Orbit](../addons/grove/patterns/orbit.txt) | Stars | Stars East |
| [Brass](../addons/grove/patterns/brass.txt) | Echoes | Echoes East |
| [Bloom](../addons/grove/patterns/bloom.txt) | Petals | Petals East |
| [Haven](../addons/grove/patterns/haven.txt) | Shelters | Shelters East |
| [Vector](../addons/grove/patterns/vector.txt) | Arrows | Arrows East |
| [Tide](../addons/grove/patterns/tide.txt) | Currents | Currents East |

Each design has 64 variants, using seeds 8 through 71. An eight-by-eight grid of instances is placed twice, with six meters between adjacent origins. The resulting 774 props include the six originals, 384 variants and their 384 matching instances.

## What a pass means

- **Shape differences.** For each near mesh, the test rounds local XYZ positions to the nearest millimeter, removes duplicates and sorts the resulting set before hashing it. All 384 sets must differ. Reordering triangles, splitting a texture seam or changing color alone cannot satisfy this check. A millimeter-scale difference may still look identical from play distance.
- **Three detail levels.** Each variant must fit its declared bounds, have positive triangle counts that decrease with distance and stay within the 8,192-triangle near limit. All 1,152 meshes are checked for degenerate triangles, finite coordinates, unit normals, texture coordinates and tangents. The sums in `triangles` count one of each variant. `total_triangles` counts both sets of placements plus the six originals at near detail. A budget one triangle below the scene total must be rejected.
- **Sharing and persistence.** The test keeps a reference prop alive while instantiating its matching copy, then releases both before testing the next pair. Each pair must share all three mesh resources. After loading the saved world the probe regenerates the 1,152 meshes and compares their ordered triangle positions against the original measurements.
- **Change scope.** Only the channel of the Blades part changes on the 63 unlocked members of Stars. The triangle positions stay fixed while the vertex colors change. Stars 2 keeps its design, and the source prop, Stars East and all unrelated collections stay unchanged. The trial checks commit, undo, redo and reopening. Moving the blades on the selected Stars 3 must change its geometry and preserve the other part definitions.
- **Pages.** Each collection occupies nine 16-meter payload pages. The originals use four more. The collection edit must preserve 103 of 112 pages, and the selected edit must preserve 111. This accounting excludes the manifest and routing indexes.

This headless test does not measure frame rates, simultaneous residency of every object or visual quality. It exercises six source designs and deterministic changes within those designs. Review fit, silhouette, proportions, material response and the transition between detail levels in the intended scene before shipping.
