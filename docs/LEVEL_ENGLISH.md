# Walkable structures in Grove

Start with a blank project and paste the following into **English** mode. Review the proposed scene, apply it and play.

```text
Build a five-story lodge building named Ray at (0, 0).
Start in Main at (0, 18) at elevation 0.
```

Walk north to the front landing. Turn east to climb the first flight. At the corner turn north and follow the bridge to the second floor. The route turns around the building on every floor. The building command supports one through twelve stories. It produces separate props, including five rooms and four flights in this example. You can select any part and refer to it as **it**.

```text
Set the style of Ray 3 to gallery.
Paint Ray 3 #a06bde.
Disable windows on Ray 4.
Add a lantern named Star at (0, 0) at elevation 16.
Move Star onto Ray 5 at (3, -3).
```

Rooms measure 20 by 20 meters, with four meters between floors. Leave 14 meters on each side of the center for the full footprint, plus space to approach. Floor IDs run from `ray_1` to `ray_5`. Each floor has a landing such as `ray_landing_2`. Each connection has stairs, a corner and a bridge such as `ray_stairs_1`, `ray_corner_1` and `ray_bridge_1`. Only the top floor needs a roof. Moving an individual record leaves its neighbors in place.

## Design the route yourself

Try each block in this section in a fresh project. Dimensions are local width by depth in meters. Coordinates are the center of the footprint in world X and Z. Positive X points east, positive Z points south. Elevation sets absolute world Y. Omitting it on a new walkable structure uses zero.

```text
Build a 10 by 8 gallery room named Atrium in Main at (0, -8) at elevation 4.
Give Atrium front and back doors.
Build a 4 by 8 staircase named Approach at (0, 0) from elevation 0 to 4 facing north.
Build a 4 by 10 footbridge named Span at (0, -17) at elevation 4 facing north.
Build a 4 by 4 deck named Landing at (0, -24) at elevation 4.
Build a 4 by 8 ramp named Return at (0, -30) from elevation 0 to 4 facing south.
Build a 6 by 6 tunnel named Arches at (0, -37) at elevation 0.
Start in Main at (0, 7) at elevation 0.
```

The stair top meets the front door at Z = −4. The back door meets the bridge at Z = −12. The ramp faces south because its **upper** end touches Landing. Walk north through the room and across the bridge to descend through the tunnel.

The next example calculates spans directly from two endpoints.

```text
Build an 8 by 8 room named Low at (-8, 0).
Build a 4 by 4 deck named High at (6, 0) at elevation 4.
Connect Low to High with a ramp named Climb.
Copy High as Far at (6, -16).
Connect High to Far with a footbridge named Walk.
Stack a room named Loft above Low.
Add a lantern named Light at (0, 1).
Move Light onto Loft at (-8, 0).
```

**Connect** fits the clear gap between two level surfaces in the same zone. Align the centers on X or Z and use rotations that are multiples of 90 degrees. A footbridge needs equal elevations. A staircase or ramp automatically ascends toward the higher end. The connector opens matching room doors and disables the pair of side rails when a deck or bridge requires side access. Turn a tunnel so it faces the connector. Review the result for unrelated objects in the path.

**Stack** copies a room’s dimensions, style, openings and rotation, removes the lower roof and places the upper floor one rise above it. Add access separately. **Copy** duplicates a structure at new coordinates and optionally a new elevation or zone. **Move onto** samples the destination floor at the given point, defaulting to its center. Those commands set positions once. Later edits do not automatically move connected pieces or objects placed on them.

## Refine the selection

These are individual edits for a compatible selection. Use a display name, `props.id` or `it` for the target.

| Intention | English instruction |
| --- | --- |
| Dimensions | Resize it to 14 by 12. |
| Individual dimensions | Set the width of it to 12. |
| Rise or enclosure height | Set the rise of it to 4. |
| Floor elevation | Set the elevation of it to 0. |
| Geometry | Set the shape of it to ramp. |
| Appearance | Set the style of it to workshop. |
| Rotation | Rotate it to 90 degrees. |
| Tint | Paint it teal. |
| Room openings | Give it front and back doors. |
| Seal a room | Give it no doors. |
| Add an opening | Add a right door to it. |
| Close an opening | Remove the back door from it. |
| Side guards | Disable rails on it. |
| Windows | Enable windows on it. |
| Roof | Disable roof on it. |

- Rooms and tunnels need at least 4 by 4 meters. Other surfaces need at least 2 by 2. Each dimension can be up to 64 meters. Resize in meters.
- Rise ranges from 2.6 to 12 meters. Stairs and ramps climb at most 0.65 meters per horizontal meter. Their low end is local front (+Z) and their high end is local back (−Z). North, west, south and east correspond to yaw 0, 90, 180 and −90 degrees.
- Room doorways are centered on local sides. Tunnels open through their front and back. Rails guard the left and right sides of a deck, bridge, ramp or staircase. A level roof is walkable. Check headroom and the route after changes.
- Styles are studio, lodge, gallery and workshop. The standalone lodge or gallery command still creates the earlier building type. Use **room** for stackable rooms and **footbridge** for walkable bridges. A plain bridge without dimensions keeps the earlier decorative prop behavior.

## Place the player and other props

```text
Build a 10 by 10 room named Upper at (0, -8) at elevation 4.
Add a portal named Gate at (0, 4) to Main at (0, -8).
Set the elevation of Gate to 0.
Set the arrival elevation of Gate to 4.
Add a sign named Marker at (2, -8) at elevation 4.
Start in Main at (0, -6) at elevation 4.
Set the spawn elevation to 4.
```

Elevation accepts −128 to 256 meters. Literal zero means world zero, even above or below the local terrain. Ordinary props, spawn points and portal destinations use terrain height when the override is absent. Clear them with **Reset the elevation of Marker**, **Reset the spawn elevation** or **Reset the arrival elevation of Gate**. A walkable structure always has a floor elevation. Actors can use [named surfaces and elevated stops](TRAVEL_ENGLISH.md). Enemies still use ground navigation. Check player clearance and run the route in Play, especially after moving a portal or changing terrain.

## Use a model

Start the prompt with `@structures` to interpret free-form requests about playable architecture. Without it, the general model handles the prompt. Configure `agents.structures` in `grove.agents.json` as described in [Models](MODELS.md). The local model and pasted JSON use the same compiler. A model can return a proposal like this one.

```json
{
  "commands": [
    "Build a three-story gallery building named Prism at (0, 0).",
    "Disable windows on Prism 2.",
    "Paint Prism 3 amber."
  ]
}
```

A single `command` string or a normal `ops` array also works. In Team, use `@structures new` for new records, `@structures props.prism_2` for an existing floor and `@structures world` for player start settings. Give each task a separate line and put a colon after the target. English and Brief can compose mixed edits in one proposal. Always review what changed, especially counts, coordinates, angles and elevations. The automated provider tests exercise supplied JSON replies. They do not measure the reliability of any particular model.
