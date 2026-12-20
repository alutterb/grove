# Playing a component in Godot

## Try The Orrery

Start in a spare, empty Grove project. In **English**, paste [the full request](../examples/components/orrery.txt), preview, apply and play. The two components in this study give different props a shared reaction. Every rule in the example lives in the project.

1. Hold **W** until the striped red sun displays **Use**.
2. Face the sun and press **E** three times, about one second apart. Each pulse adds 0.42 units of energy. The sun loses 0.08 units per second while it is charging. If the planets stay red, keep tapping.
3. Once the sun and its three satellites turn blue, strafe right with **D**. Approach the amber Daybreak gate and press **E**. The gate is about three meters to the right of the sun and five meters farther into the scene.
4. In Dawn, the other star begins shining because it sees the shared flag. You can return through the portal behind you.

The sun’s charge belongs to that particular sphere. The flag named `aligned` belongs to the whole game. In Dawn the second star has received zero interactions, but its tick rule sees `flag_aligned` and raises its own charge to one. A newly mounted object reads its current values as soon as the player sees it.

**Try a local edit.** In English, preview `Tune power on props.sun to 0.27.` The second star still uses the original 0.42. Three quick presses can now produce at most 0.81, so the Daybreak gate stays locked until the player keeps charging. The objective list in this example counts three presses before it points toward the gate. Its wording remains independent of the tuned threshold. To restore the original tuning, use `Reset parameter power on props.sun.`

## What happens when a prop is used

- The ordinary controller checks distance and visibility, then game state checks the scene and prerequisites. A bound sphere, box or other ordinary prop becomes an **E** target even if it has no text.
- The component runs before any success event or objective payout. Assignments in the same event read the same input snapshot. The use count increments after a successful use.
- If an objective cannot pay its reward, the whole interaction is rolled back, including the prop’s variables, use count, player health and flags.
- A component can set ordinary game flags. Shared dialogue, doors, objective conditions and other components can consume them. Attach to ordinary props and control pickups and portals through flags.
- The material receives instance variables and parameter values. Vertex displacement moves the visible mesh. The physical shape and interaction point stay in place.

See [authoring components](COMPONENT_ENGLISH.md) for the command syntax and [expressions](COMPONENT_FORMULAS.md) for the numeric rules.

## Time and location

During active play the controller runs a fixed component step every 0.05 seconds. The active scene’s bindings advance in sorted prop-ID order, including those whose mesh is outside the streaming window. When multiple props write a shared flag, later callbacks see earlier updates. In scenes with explicit elevations, a component’s `distance` includes the vertical gap between the player’s feet and the prop’s base. Ground-only scenes keep their horizontal measurement. Both work while a prop is outside the streaming window. See [walking between floors](LEVEL_PLAYER.md) for an example.

Moving to a different scene freezes prior-scene variables and begins a new substep. Pausing, opening a menu or reading dialogue suspends these gameplay steps. The shader’s built-in `time` uses Godot’s visual clock. Drive animation through a saved variable when it needs to follow gameplay time exactly.

A speed output sets a multiplier on the instance. Active-scene factors combine in stable order, keeping the result between 0.1 and 5. The controller applies it to movement and sprinting. Healing changes player health by a rounded amount within 1–100. An event-only rehearsal has no passage of gameplay time. For timing-sensitive behavior, run component tests with explicit ticks and play the level.

## Save compatibility

The usual **F5** and **F9** commands persist and restore each instance’s variables, use count, elapsed component time and speed, as well as the unfinished 0.05-second step. A new game starts from the authored defaults. Unbound worlds retain their older save layout.

| Change | Existing saves |
| --- | --- |
| Add or edit a component’s own tests | The gameplay fingerprint stays the same. Test definitions stay out of the exported game. |
| Adjust formulas or parameters while retaining binding IDs and variable names | Approve a compatible migration for the new revision. Previous values are retained and the next event runs the revised logic. |
| Add or remove a binding, change its prop or component ID, or add, rename or remove a stored variable | Start a fresh game. Grove rejects a migration that would reinterpret instance data. |

A matching schema cannot establish that two formulas mean the same thing. Play through an older save before releasing a behavioral change. Retune an objective that originally depended on a different threshold.

## Repeat the measurements

Use desktop Godot 4.8 from the project directory. The controller test uses a private directory. Its checks include a failed payout, corrupted save contents, migration, physical controls, menu pause, movement speed and remounting a prop from a page.

```sh
godot --headless --fixed-fps 60 --script tests/component_runtime_test.gd
```

The following POSIX shell commands build the study from its English request, then launch the exported player with a keyboard replay. The build expects a fresh directory and writes `Orrery.pck` plus the editable `Orrery.json` and its `Orrery.json.parts/` folder. Keep both editable items together. The standalone pack is self-contained.

```sh
out="$(mktemp -d)"
godot --headless --script docs/measurements/orrery_build.gd -- "$out"
godot --headless --fixed-fps 60 --main-pack "$out/Orrery.pck" \
  --script "$PWD/docs/measurements/component_walk.gd"
```

Run `godot --main-pack "$out/Orrery.pck"` to play directly. To record the same walk on a desktop with graphics available, run the following command.

```sh
godot --resolution 1280x800 --fixed-fps 20 --write-movie "$out/Orrery.avi" \
  --main-pack "$out/Orrery.pck" --script "$PWD/docs/measurements/component_walk.gd"
```

The measured walk used 753 physics ticks and traversed 15.573 meters by keyboard. Between the first and second presses, the charge dropped from 0.412 to 0.332. After the second press it measured 0.744. The third press brought it to 1.0 and opened Daybreak. All 30 playback checks passed. The recording measures behavior in one small game, with no claim about sustained frame rates on player hardware.
