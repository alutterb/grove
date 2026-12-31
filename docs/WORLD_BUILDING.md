# From an empty sky to a walkable space

New projects still open empty. To change an existing game, choose a zone and edit its ground or one of its objects. To try the example below, start with a fresh project. **Project → New empty scene → Apply** replaces the current world. Export an existing design first if you want a separate copy.

## Build a hilltop gallery

Paste this into **Brief**. It uses Grove's built-in English grammar and needs no model.

```text
Call the game "Open Studio". Enable navigation.
Set the theme to dreamlike, standard graphics, poetic.
Start in Main at (0, 13).
Set the biome of Main to heath.
Raise a hill named Rise in Main at (0, -10) by 3 meters with radius 29.
Flatten a pad named Court in Main at (0, -10) to 3 meters with radius 10.
Build a gallery named Loft at (0, -10).
Resize Loft to 12 by 8 meters. Add a partition across Loft.
Give Loft front and back doors. Paint the trim of Loft navy.
Add a fluted urn named Moon at (0, -12.2).
Set the mesh size of Moon to (1.2, 2.1, 1.2).
Give Moon 48 sides. Finish Moon with glazed cobalt ceramic.
Give Moon detail distances of 6 and 18 meters.
Make Moon say "Touch the glaze and see the color change."
Add a goal named Visit: use Moon. When Visit is complete set seen true.
When seen is true finish Moon with polished jade marble.
```

1. Click **Preview → Inspect terrain and buildings**. Check the 3 m foundation, dimensions, doorways and triangle counts. Select **Loft → Frame** to see through its roof. Moving a whole building leaves furniture and occupants at their own world coordinates.
2. Choose **Apply → Play**. Walk uphill, go through the entrance and the internal doorway, face the urn and press **E**. Closing its note reveals the jade surface. The project has a goal and uses no combat, inventory, journal or progression.
3. Return to the editor. Select **Loft**, switch to **English**, and paste the following. Each line targets one feature. Preview both together, then apply or discard.

```text
Set the doorway width of it to 3 meters.
Set the biome of Main to snow.
Set the LOD distances of Moon to 8 and 24 meters.
```

To see how a moving character can use the same room, [preview Ridge House](BRIEFS.md#preview-a-sample-brief) using `examples/ridge_house.brief.txt`. The [full brief](../examples/ridge_house.brief.txt) links an object to a goal and a keeper's response. Its [walkthrough](WALKTHROUGH.md) verifies the route using player inputs. A second [navigation example](NAV_TILES.md) sends a scheduled visitor through a gallery. An [encounter example](ENCOUNTERS.md) uses the same walls and slopes for perception, projectiles and cover.

## Choosing how to edit

| I want to change | Where to start | What stays in place |
| --- | --- | --- |
| Shapes, biome or walking angle | [Terrain](TERRAIN.md) | Named features are independent. Changing a color patch leaves heights intact. |
| Footprint, openings, divider, roof or colors | [Buildings](ARCHITECTURE.md) | The object ID and links survive. The preview hides the roof. |
| A prop's triangle count at distance | [Mesh detail](LOD.md) | The same collision shape, target and surface rules apply at all distances. |
| An actor's route | [Navigation](NAV_TILES.md) | Schedules and reactions use the shared walking limit and doorway geometry. |
| Whether a save can be reused | [Site migration](SITE_MIGRATION.md) | A compatible revision may share a save family after review. Changed elevations and obstructed entrances require a fresh run. |

For freer phrasing, enable a local model and use **AI team** or choose the [Terrain, Architecture or Detail specialist](SITE_ROLES.md). Each can change one field on a selected record. Use **Brief** for the initial structure and review each model proposal. The model and prompt for every role can be set in [grove.agents.json](../grove.agents.json). The default grammar and the exported game run locally without weights or an account.

## When a route fails

Check the spawn point, door clearance and any objects blocking the entrance. For a level approach, extend the pad over the full footprint with room for interpolation. If its edge is too steep, widen the transition with a broader hill or reduce the rise. An abstract goal can be reachable in a logic preview even when a physical approach is blocked.

Grove currently supports one elevation for each horizontal position, single-story rectangular buildings and one optional divider per building. There are no stacked floors, caves or stairs. Vegetation and distant scenery are decorative. The entire terrain surface is prepared when its zone opens. A large scene may pause there even if objects stream smoothly afterward.

## Repeat the checks

From the project folder, run the following with a desktop Godot 4.8 binary on the path.

```sh
godot --headless --fixed-fps 60 --script tests/highland_test.gd
godot --headless --fixed-fps 60 --script tools/walkthrough.gd -- examples/ridge_house.brief.txt "Complete Trail within 60 seconds"
python3 tools/verify.py --only samples
```

For on-screen rendering checks run `python3 tools/render_checks.py` with a desktop display. [Testing](TESTING.md) explains scope, replay and the separate performance limits.
