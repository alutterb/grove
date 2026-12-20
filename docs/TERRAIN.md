# Shape a landscape in English

Choose **Project → New empty sky**. In **English** with **Auto** scope, paste these lines and choose **Preview**. Review the changes to Main, then **Apply** and **Play**. The same lines work in a [Brief](BRIEFS.md).

```grove
Set the biome of Main to meadow.
Raise a hill named Ridge in Main at (0, -9) by 4 meters with radius 14.
Dig a basin named Pond in Main at (-8, 4) by 2 meters with radius 6.
Flatten a pad named Site in Main at (0, -9) to 4 meters with radius 6.
Paint a snow patch named Cap in Main at (0, -12) with radius 9.
Set the maximum slope of Main to 32 degrees.
```

The hill and basin change the ground you walk on. The pad levels the summit. Snow changes the surface color. The basin stays dry. For a gentler climb, widen Ridge to 29 m. For a building on the summit, increase Site’s radius to 9 m first. See [Ridge House](../examples/ridge_house.brief.txt) for a complete scene.

## Refine one feature

Each name identifies a feature within its zone. With a zone selected, you can leave out `in Main`. Terrain edits preserve other zone fields and objects. A fresh project retains its empty sky until you opt in. A zone’s first terrain command starts with meadow unless you specify a different biome.

| Request | Result |
| --- | --- |
| `Set the radius of Ridge in Main to 29 meters.` | Spread the same rise over a longer approach. |
| `Set the height of Ridge in Main to 5 meters.` | Change the rise around the pad. Site keeps its absolute elevation. |
| `Set the radius of Site in Main to 9 meters.` | Level a wider foundation before adding a building. |
| `Set the depth of Pond in Main to 3.5 meters.` | Deepen the basin. Use a positive depth. |
| `Move basin Pond in Main to (-15, 6).` | Move the depression without recreating it. |
| `Set the biome of patch Cap in Main to heath.` | Repaint the patch without changing the terrain’s height. |
| `Set the biome of Main to canyon.` | Change the underlying palette and the distant landscape. Keep existing patches. |
| `Remove terrain feature Cap from Main.` | Reveal the underlying biome. |
| `Clear terrain from Main.` | Remove all terrain features and the walking slope setting. Restore Main’s previous scene style. |

## Rules for shaping the ground

- Coordinates are `(X, Z)` in meters. Hills add height and basins subtract it, tapering smoothly to zero at the radius. Overlapping hills and basins add together.
- Pads apply after hills and basins. Each pad sets the grid points inside the radius to an absolute elevation. Its outer edge blends back into the surroundings over 55% of its radius or 2 m, whichever is greater. The last pad wins where interiors overlap. Leave at least 1.5 grid intervals between a building’s furthest corner and the pad edge to allow for interpolation.
- Choose `meadow`, `snow`, `canyon`, `heath` or `dune`. A patch covers the inner 65% of its radius and blends over the remainder. Later paint overlays earlier paint. The zone biome sets the atmosphere and distant ridges. The game’s mood still affects the light and sky.
- Walking slope defaults to 40° for terrain and accepts 5–45°. This sets the player’s floor angle and the slope limit for [navigation](NAV_TILES.md). Widen a steep hill or lower the pad if walkers cannot reach the summit.
- A zone accepts up to 64 features. Heights and depths range from 0 to 64 m. Pads can also sit below zero. Final ground heights are capped at ±64 m. Feature centers must lie inside the playable square. Radii range from one grid interval to twice the zone extent.
- The default extent is ±45 m. To build farther out, use `Enable streaming` and `Set the world extent to 1024 meters` before adding features. The grid interval is the extent divided by 128, rounded up to the next whole meter. This gives 1 m at ±45 m and 8 m at ±1,024 m. On large maps, use radii spanning several grid intervals. Small edits between vertices may have little visible effect.
- Repainting an existing surface can preserve a [save migration](MIGRATION.md). Adding or removing terrain, changing its geometry, spacing or walking slope requires a new run.

## Runtime limits and verification

The editable surface has one height at each horizontal position. It cannot represent overhangs, caves, stacked floors, or water. Shapes are authored before play. The field loads with the active zone, even when separate objects stream by cell. It uses up to 81 mesh tiles of at most 32 × 32 cells each, including an extra grid interval past the playable boundary. At most 133,128 triangles form the walkable surface and its matching collision shapes. Tiles receive shadows from objects and use surface normals for hillside lighting.

Distant ridges and up to 760 instanced tufts and flowers are decorative. Vegetation grows on gently sloping meadow and heath away from pads and building footprints. The distant ridges have no collision.

Run `godot --headless --script tests/terrain_test.gd` from the project directory to exercise authoring, validation, shared tile edges and 98 real physics rays at two extents. The tests require the sampled surface and collider to agree within 0.1 mm at each probe. Running the same script with a graphical display also checks the rendered vegetation transforms.
