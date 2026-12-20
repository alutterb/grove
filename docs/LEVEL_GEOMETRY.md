# Walkable geometry

A floor is a named scene object. Give it dimensions, openings, a look and a height. Use the same six pieces to arrange a parkour course, a gallery, an industrial yard or several paths that cross at different elevations.

## Build the first route

Start from a blank project in **English** mode. Preview this request, apply it and walk north to the lantern.

```text
Build a 6 by 4 deck named Quay at (0, 8) at elevation 0.
Build a 12 by 10 room named Hall at (0, -7) at elevation 4.
Connect Quay to Hall with a staircase named Steps.
Set the style of Steps to lodge.
Set the style of Hall to gallery.
Give Hall a front door.
Add a lantern named Beacon at (2, -5).
Place Beacon onto Hall at (2, -5).
Start in Main at (0, 8).
```

The north edge of Quay is at Z = 6 and Hall’s front wall is at Z = −2. **Connect** fits the stairs into the eight meters between them. The lantern sits at Y = 4.

## Run a second path over the first

Return to the same project and apply this second request.

```text
Stack a room named Loft above Hall.
Disable windows on Loft.
Set the rise of Loft to 5.
Give Loft a front door.
Add a right door to Hall.
Build a 4 by 8 ramp named Rise at (10, -7) from elevation 4 to 8 facing east.
Build a 4 by 16 deck named Turn at (16, -1) at elevation 8.
Disable rails on Turn.
Build a 4 by 4 deck named Corner at (0, 5) at elevation 8.
Disable rails on Corner.
Build a 4 by 12 footbridge named Walk at (8, 5) at elevation 8 facing east.
Connect Corner to Loft with a footbridge named Link.
Build a 4 by 12 tunnel named Passage at (0, -7) at elevation 0 facing east.
Disable roof on Passage.
```

From Hall, head east up the ramp, south along Turn, west across Walk, then north to Loft. At X = 0, Z = −7 you can now stand in Passage at Y = 0, Hall at Y = 4, or Loft at Y = 8. Loft’s roof sits at Y = 13. Turn and Corner have open sides so you can change direction. Watch the edges.

**Stack** removes the old roof so the upper floor becomes the new ceiling. **Connect** and **Place onto** set positions once. When you move or resize a piece, check the seams and any objects resting on it. See [language commands](LEVEL_ENGLISH.md) and [walking between floors](LEVEL_PLAYER.md).

## Keep this route playable

After applying both requests, open **Project → Game checks**, enter these two lines and select **Run checks**. The two coordinate stops guide the player around the turn at the far end of the ramp. The named stops pick the correct height automatically.

```text
Check the landings.
Walk to Hall then (16, -7) at elevation 8 then (16, 5) at elevation 8 then Corner then Loft then Corner then (16, 5) at elevation 8 then (16, -7) at elevation 8 then Hall then Quay within 60 seconds.
```

The reference run in Godot 4.8 reached all ten stops and returned to Quay in 50.63 seconds of simulated time. Remove Hall’s right door and rerun the check to see where the route breaks. Restore it with `Add a right door to Hall.`

## Choose the right piece

| Piece | What the player encounters |
| --- | --- |
| Room | A floor with four walls, centered 2.4 m doorways on chosen sides, optional open windows and a walkable roof. |
| Tunnel | Two side walls and open ends. Place it under a structure or between elevated paths. Terrain stays in place. |
| Deck | A flat landing. Disable its side rails for a turn or a junction. |
| Footbridge | A straight span with a ribbed underside and downlights. Its deck stays at one elevation. |
| Stairs | Separate visible treads, each at most 18 cm high, over a continuous sloping collider. |
| Ramp | A continuous incline. The direction it faces is uphill. |

Local front is +Z, back is −Z and right is +X. Yaw 0 climbs north and yaw 90 climbs west. The low edge of a slope is its front. The horizontal run is the depth. The rise can be at most 65% of that run, so a four-meter climb needs at least 6.154 meters of depth. All pieces are centered on their horizontal position.

Widths and depths range from 2 to 64 meters. Rooms and tunnels need at least 4 meters in each direction. Rise ranges from 2.6 to 12 meters. It sets the enclosure height or vertical climb. Changing rise on a flat span leaves its elevation unchanged.

## Compare the four styles

The plates use the generated runtime models. The studio lights and coordinate grid belong to the catalog.

| Studio | Lodge |
| --- | --- |
| ![Studio tower with narrow light bands](measurements/08-towers/studio-4.webp) | ![Lodge tower with timber bracing](measurements/08-towers/lodge-4.webp) |
| **Gallery** | **Workshop** |
| ![Gallery with inset diamonds and columns](measurements/08-towers/gallery-4.webp) | ![Workshop with vents and striped landings](measurements/08-towers/workshop-4.webp) |

To reproduce a plate, start from blank and ask for `Build a 4-story lodge building named Ray at (0, 0).` followed by `Start in Main at (0, 2).` Each room, flight, landing and bridge can be selected and edited independently. Try `Set the style of Ray 3 to workshop.`

## Geometry and physics

- A floor collision slab is 18 cm thick with its top at the requested elevation. A roof has its top one rise above the floor. A stair flight or ramp uses a convex solid with vertical end faces so the landing joint stays flush. Side guards are 1.05 m high, including along a slope.
- Collision covers the structural surfaces. Decorative inlays, lamps and trim do not add snag points. Window bays have solid sills, sides and lintels. A short wall segment may have too little room for a window.
- The editor can hide the roof and individual walls. Runtime geometry uses one static body and up to three mesh batches per piece. A finish affects the main surfaces while trim and light colors stay legible.
- Geometry budgets count every instance at full detail, including roofs and ornament. A bounded cache reuses counts when floor specifications repeat. The tests compare the counts against the emitted mesh triangles.
- For actor routes across stacked surfaces, see [multilevel navigation](TRAVEL.md). Ground-only paths keep their earlier behavior.

Run the checks from the Godot project directory.

```sh
godot --headless --fixed-fps 60 --script tests/levels_geometry_test.gd
godot --headless --script tests/geometry_test.gd
```

The first command checks aperture rays, rotated walls, roofs, guard rails, finite height queries and both directions of travel across maximum-grade seams. The second compares runtime and budget geometry across the full prop kit. To refresh all 48 tower plates on a machine with a display, run the following command.

```sh
godot --audio-driver Dummy --resolution 832x624 --script docs/measurements/tower_catalog.gd
```
