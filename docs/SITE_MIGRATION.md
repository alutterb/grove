# Keep saves when changing a site

Grove saves the player’s zone and horizontal coordinates. A moving actor can also have a saved position in an unloaded zone. When **Keep compatible saves** is on, Grove checks every existing zone before approving the revision. The check runs without opening individual save files. It protects a player standing in an entrance even when the current spawn is well outside the building.

## Try a safe change

Start a new world with this **Brief**.

```text
Set the biome of Main to meadow.
Raise a hill named Ridge in Main at (24, 16) by 3 meters with radius 9.
Build a gallery named Atrium at (0, 0). Give Atrium front and back doors.
Add a fluted urn named Vase at (12, 0).
```

Play and save in the front doorway. Preview these changes and choose **Keep compatible saves** in the review.

```text
Set the biome of Main to snow.
Paint a heath patch named Heather in Main at (24, 16) with radius 6.
Set the building style of Atrium to lodge. Disable occlusion on Atrium.
Color Atrium red. Finish Atrium with brushed brass.
Paint the trim of Atrium blue. Paint the roof of Atrium teal. Paint the floor of Atrium gold.
Give Vase detail distances of 8 and 24 meters.
```

After applying the revision, load the earlier save and walk through the same doorway. Now preview `Remove the front door from Atrium` and choose **Keep compatible saves** again. The proposed wall would fill the saved entrance. Grove refuses compatibility and identifies the building. Cancel this edit to preserve the current layout, or archive the world and its slots and start a new run with the revised layout.

## Which edits can share a save family?

| Edit | Compatibility |
| --- | --- |
| Change an existing terrain’s biome, add or edit paint, or rename a terrain feature | Allowed. The ground underfoot stays the same. |
| Add or remove terrain, change the slope limit, edit a hill, basin or pad, or reorder physical features | Requires a new run. Later overlapping pads can override earlier ones. |
| Increase the playable extent | Allowed if terrain sampling stays the same in existing zones. Coarser sampling can change the ground beneath a saved position. Decreasing the extent already requires a new run. |
| Change building style, tint, trim, roof or floor colors, wall finish or occlusion, or edit [prop detail distances](LOD.md) | Allowed. These keep the collision shapes intact. |
| Add a building to an existing zone, move or rotate it there, replace it with another kind of prop, or change its physical shell | Requires a new run. Dimensions, partitions, entrances, opening widths, windows and roofs affect collision shapes. |
| Change the order of door names or specify a previously implicit default | Allowed if the resolved geometry is unchanged. |
| Remove an unreferenced building | Allowed. A separate rule still protects goal targets. |
| Create a new zone with terrain and buildings | Allowed. No prior position can refer to that new zone. |
| Rename an existing zone or building | Supply the one-to-one ID mappings in the [migration guide](MIGRATION.md). The replacement zone inherits the same geometry checks. |

All other save compatibility checks still apply. These checks cover authored terrain and walkable buildings. Review ordinary prop collisions, portal arrivals, scripted requirements and paths through the revised scene in play. An approved revision cannot guarantee every objective remains reachable.

## Reproduce the test

Run `godot --headless --fixed-fps 60 --script tests/site_migration_test.gd` from the project directory. The test checks a blocked entrance against navigation, then loads a temporary save through two approved revisions with both editor and exported-world fingerprints. It verifies player and simulated actor coordinates, actor ground height, doorway access and the original slot contents. No project save is used.
