# Walkable buildings

For stacked buildings, connected rooms, bridges and stairs, see [walkable structures](LEVEL_ENGLISH.md).

A building is one editable prop in the scene you are already playing. You can walk through it, look out the windows and place ordinary objects on either side of an interior wall. The fresh world stays empty. The older `house` prop is still solid scenery.

## Make a two-room space

Paste these lines into an empty project. Stand facing the entrance and walk forward through both rooms.

```text
Build a lodge named Haven at (0, -10).
Resize Haven to 12 by 10 meters.
Give Haven front and back doors.
Add a partition across Haven.
Set the doorway width of Haven to 3 meters.
Set the wall height of Haven to 4.5 meters.
Paint Haven teal.
Paint the trim of Haven navy.
Paint the roof of Haven #334453.
Paint the floor of Haven brown.
Add a lantern named Reading Light at (3, -12).
```

The editor hides the roof so you can place objects from above. Play restores the roof and physical ceiling. Use `Remove the roof from Haven` for an open courtyard and `Add the roof to Haven` to enclose it again. Furniture and occupants have their own world positions. Moving or rotating the building leaves those records where they are.

## Revise one part

Use the prop's name, its exact path such as `props.haven` or `it` when selected. These examples are independent edits.

| Instruction | Result |
|---|---|
| `Create a 10 by 8 red gallery named Court at (14, 8).` | Set dimensions and paint during creation. |
| `Set the building style of Haven to workshop.` | Swap the architecture and default palette. Existing paint overrides remain. Other styles are studio, lodge and gallery. |
| `Give Haven left and right doors.` | Replace the complete set of entrances. |
| `Add a left door to Haven.` | Keep existing openings and add one. |
| `Remove the back door from Haven.` | Seal a particular opening. Keep at least one entrance. |
| `Add a partition along Haven.` | Run the divider from front to back. Across runs from left to right. Both have a central doorway. |
| `Remove the partition from Haven.` | Restore a single room. |
| `Disable windows for Haven.` | Replace window openings with full walls. Use `Enable windows for Haven` to restore them. |
| `Rotate Haven to 90 degrees.` | Rotate the structure, collision, openings and navigation together. |
| `Disable occlusion for Haven.` | Omit this building's static wall occluder. Restore with `Enable occlusion for Haven`. |

## Preparing a site

The full rotated wall footprint must fit within the zone and rest on level ground. Grove clears meadow grass around the footprint. For a sloped site, start a new world and try these lines together.

```text
Set the biome of Main to meadow.
Raise a hill named Ridge in Main at (0, -10) by 4 meters with radius 15.
Flatten a pad named Site in Main at (0, -10) to 4 meters with radius 11.
Build a 12 by 10 studio named Haven at (0, -10).
```

Extend the pad past the corners and leave room for the terrain grid. If validation detects a slope, it suggests a radius for the current zone. Ensure the approach is also traversable. A steep plateau may require gentler surrounding slopes.

## Data and physical limits

`props.<id>` uses `kind` equal to `building` and a `building` dictionary. Every key below is optional. Keep prop scale at 1. Use building dimensions to resize. Apply a surface finish to the walls or paint the whole shell with the prop color. A replacement mesh or prop texture is incompatible with these openings.

| Building field | Default | Accepted values |
|---|---|---|
| `width`, `depth` | 10, 8 | 6–30 meters between wall centerlines |
| `height` | 4 | 3–8 meters to the ceiling |
| `style` | `studio` | `studio`, `lodge`, `gallery`, `workshop` |
| `doors` | `["front"]` | One to four distinct sides from front (+Z), back (−Z), left (−X) and right (+X) before rotation |
| `door_width` | 2.4 | 1.6–5 meters, at least 2 meters less than the shorter dimension |
| `partition` | `none` | `none`, `across` or `along` |
| `roof`, `windows`, `occlusion` | true | Independent booleans |
| `trim_color`, `roof_color`, `floor_color` | Style palette | Hex RGB strings such as `"#336699"` |

Walls are 24 cm thick. Each door is a centered, permanently open passage 2.65 meters high. A divider meeting an entrance stops short by 1.25 meters to preserve access. Validation rejects combinations that leave too little wall for this clearance. Windows have solid sills 1.05 meters high and open space up to 2.5 meters. Short wall sections stay solid. Navigation treats the sills as obstacles while physical rays can pass through the openings.

The original building command supports one rectangular story and one optional divider per building. Use the [multistory commands](LEVEL_ENGLISH.md) for stacked rooms, staircases, ramps and bridges. It does not supply hinged doors, arbitrary floor plans, stairs, room-by-room visibility or automatic furniture placement. The optional Godot occluder covers solid masonry only. It helps the renderer skip hidden objects when enabled and has no effect on collision or movement.

Run `godot --headless --fixed-fps 60 --script tests/architecture_test.gd` from the project folder to check authoring, physical traversal, occlusion geometry, terrain validation and the editor cutaway.

## Measure real occlusion

Run this command from the project folder with a desktop display. Godot's headless driver has no drawing viewport.

```sh
godot --resolution 1024x768 --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 60 --script docs/measurements/occlusion.gd
```

The test holds the camera still and places 35 separate boxes behind the near wall, all inside the view frustum. It reads Godot's visible object and triangle submission counters with occlusion off, on and off again. A second pass moves the entrance onto the camera axis, keeping every probe inside the opening.

| Godot 4.8 GL Compatibility | Off | On | Off again |
|---|---|---|---|
| Solid wall | 38 objects, 1,344 triangles | 2 objects, 888 triangles | 38 objects, 1,344 triangles |
| Open doorway | 38 objects, 1,344 triangles | 38 objects, 1,344 triangles | 38 objects, 1,344 triangles |

These are renderer submissions for a controlled fixture. They do not measure frame time or imply the same savings in a populated game. The check allows time for Godot to build its occluders asynchronously, verifies the hidden probes drop out of submission, then verifies the open doorway keeps them visible.
