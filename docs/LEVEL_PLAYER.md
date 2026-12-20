# Walking between floors

## Try an elevated room

Start with a blank Grove project. In **English**, preview and apply the following request, then play.

```text
Build a 4 by 8 staircase named Steps in Main at (0, 1) from elevation 0 to 4 facing north.
Build an 8 by 8 room named Hall in Main at (0, -7) at elevation 4.
Give Hall front and back doors.
Add a sign named Notice in Main at (0, -10) at elevation 4.
Set the text of Notice to "You are four meters up."
Start in Main at (0, 7).
```

Hold **W** to climb the steps. Press **F5** halfway up, keep walking through the doorway, then press **E** when Notice comes into range. Close the note and press **F9** to return to the stairs.

To start upstairs in a new run, ask `Start in Main at (0, -7) at elevation 4.` To start at the same coordinates underneath Hall, use `Reset the spawn elevation.` For a portal called Gate whose destination is the center of Hall, use `Set the arrival elevation of Gate to 4.` The portal's own elevation determines where players can approach it in its source scene.

## Placing surfaces and objects

- Elevation measures absolute Y in meters. A value of zero means the world datum. Omitted prop heights follow the terrain. Spawn and arrival positions default to the terrain, which is also their minimum height.
- Here the north end of Steps and Hall's front opening both sit at Z = −3 and Y = 4. Match the horizontal seam and the elevation when connecting surfaces. A staircase shows separate treads over a smooth sloping collider. Terrain walking limits apply again after the player leaves the stairs.
- Give each object its own elevation. A sign or a pickup can sit above another object at the same horizontal point. The game checks reach and visibility before interaction. Floors and roofs block sight. A [component](COMPONENT_RUNTIME.md) can measure three-dimensional distance even when its prop's visual detail is unloaded. Distance alone does not test visibility.
- A walkable roof sits one rise above the floor. Remove the lower roof when stacking a new room directly above it. Arrange a stable surface beneath each arrival point and enough space for the 1.82 m player. Placing an arrival in open air starts a fall.
- Actor routines now support [stairs and other walkable surfaces](TRAVEL.md). Enemy movement remains separate. Underground excavation is unsupported.

## Resuming a run

The game records the actual height of the player's feet in zones with explicit elevations. Quicksaves, named slots and travel autosaves keep that value. A fall resumes from its saved position with velocity reset. Slot summaries include meters so two saves from different floors of one scene are distinguishable.

Ground-only zones keep the previous save format. Loading rejects missing or invalid heights in stacked zones and checks whether a saved body crosses a floor or roof slab. This check uses the capsule center line and cannot certify clearance from every wall or prop. Test each arrival in play.

After a compatible migration, cosmetic changes such as paint and style can keep saved positions. Adding, removing or moving a walkable structure in an existing scene, changing its collision dimensions or closing its doors requires a fresh run. A new scene can include new structures. Loading a matching save leaves the original file intact.

## Repeat the controller test

From the project directory, run Godot 4.8 with fixed physics input timing.

```sh
godot --headless --fixed-fps 60 --script tests/levels_player_test.gd
```

The keyboard test walks both ways over a staircase, a 32 m bridge, an elevated room and a ramp with one resident data page. It also climbs a rotated staircase at the maximum grade above terrain with a five-degree walking limit. The measured run covered 136.53 horizontal meters across 2,359 walking ticks and passed 149 checks, including level-specific interactions, page eviction, roof travel, midair restores and migration compatibility. These are functional checks. The fixed frame rate gives no estimate of rendering performance.
