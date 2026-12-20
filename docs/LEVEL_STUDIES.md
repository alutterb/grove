# Two games built from English

Try the same floor tools in a quiet exploration game and a timed challenge. Both designs disable combat, inventory, journal and progression. Each starts as a text file and runs as a standalone Godot game without a model.

| Study | Play in Godot 4.8 | Watch | Read or edit |
| --- | --- | --- | --- |
| Tides | [Tides.pck](measurements/08-games/Tides.pck) | [tides.webm](measurements/08-media/tides.webm) | [tides.txt](../examples/levels/tides.txt) · [tides.checks.txt](../examples/levels/tides.checks.txt) |
| Kiln | [Kiln.pck](measurements/08-games/Kiln.pck) | [kiln.webm](measurements/08-media/kiln.webm) | [kiln.txt](../examples/levels/kiln.txt) · [kiln.checks.txt](../examples/levels/kiln.checks.txt) |

In a scratch project, ask `Open the Tides example.` or `Open the Kiln example.` in **English** or **Brief**. Inspect the proposal with **Floors**. Applying a study replaces the current world. To build one from the original instructions instead, paste its complete text into either mode in an empty project, choose **Preview**, then **Apply** and **Play**. The separate checks files contain test requests.

To play a pack directly, run either command from the Grove project directory.

```sh
godot --main-pack docs/measurements/08-games/Tides.pck
godot --main-pack docs/measurements/08-games/Kiln.pck
```

## Tides

![Look across the upper bridge toward the observatory and its three orbs.](measurements/08-media/tides.webp)

1. Walk forward with **W**. Pass under the bridge and turn right at the trees. Use the arrow keys to turn or click in the game to use the mouse.
2. Climb the stairs, turn right at the lamp and cross the short walkway. Turn right again at the second lamp. The orange pearl is visible through the upper room's side door.
3. Halfway across the long bridge, press **F5** to save. You are four meters above the path you took through the tunnel.
4. Enter the room and aim at the large central orb. Press **E**. One shared flag turns all three orbs blue. Only the central orb completes the goal.
5. Press **F9**. You return to the bridge with the orange orbs and the goal unfinished.

### Change the walkway

Preview `Set the style of Crossing to workshop.` The long bridge changes while the stairs, upper room and shared orb behavior stay intact. Select **Passage** in the [floor inspector](LEVEL_STUDIO.md) and compare it with **Crossing**. The tunnel has no roof of its own. The bridge serves as its ceiling.

## Kiln

![Looking down the second ramp toward the amber furnace and the blue return gate.](measurements/08-media/kiln.webp)

1. Walk up the first ramp. The timer waits until you travel. Face the amber gate and press **E**.
2. You arrive four meters up in Foundry with ten seconds to act. Walk forward down the slope and use **E** on the amber furnace.
3. To try a missed deadline, wait in Foundry until the clock expires. Use the blue return gate, then the cyan console on the upper deck. Restarting begins a fresh countdown immediately. Use the amber gate again and head for the furnace.

### Change the challenge

Try `Set the deadline for Quench to 15 seconds.` Start a new run to try the longer clock. The gate, ramp geometry, expiry flag and restart control keep their previous settings. See [Timed objectives](DEADLINES.md) for more ways to change a clock.

## What the runs measure

The [keyboard script](measurements/level_walk.gd) feeds ordinary input events to each exported player. It observes positions to decide when to release **W**. It never sets player coordinates, objective progress or component values. The runs use 60 physics ticks per second and record a position every six ticks. Floor contact and vertical displacement are sampled every tick after startup. Travel and save restoration are excluded from distance totals.

| Observation | Tides | Kiln |
| --- | ---: | ---: |
| Walked distance | 63.375 m | 32.126 m |
| Airborne ticks | 0 | 0 |
| Largest vertical change in a tick | 0.0257 m | 0.0681 m |
| Resident page limit | 14 | 8 |
| Headless run | [30 checks](measurements/08-tides-headless.json) | [19 checks](measurements/08-kiln-headless.json) |
| Rendered run | [tides](measurements/08-tides.json) | [kiln](measurements/08-kiln.json) |

The headless and rendered runs match at all 276 sampled positions in Tides and all 138 in Kiln, rounded to the nearest millimeter.

The Tides run verifies the floor height on both passes, a shared material change, and the position, heading and state restored by **F9**. Kiln verifies the upper arrival, descent and completion with about 4.17 seconds remaining. Its expiry and retry path is exercised separately through the game state in [the examples test](../tests/levels_examples_test.gd). The footage covers the successful attempt. These are two specific player routes. They do not measure NPC pathfinding, handling of arbitrary prompts or frame rate on player hardware.

## Reproduce the runs

From the project directory on Linux, use Godot 4.8 and a fresh folder. The build step reopens each partitioned JSON world before packing it. Keep the matching `.json.parts` directory with each JSON file. The playable packs are self-contained.

```sh
out="$(mktemp -d)"
walk="$PWD/docs/measurements/level_walk.gd"
godot --headless --script tests/levels_examples_test.gd
godot --headless --script "$walk" -- --build "$out"
for title in Tides Kiln; do
    XDG_DATA_HOME="$(mktemp -d)" godot --headless --fixed-fps 60 \
        --main-pack "$out/$title.pck" --script "$walk"
done
```

The script prints a `LEVEL_WALK` JSON record per run. Compare the [build report](measurements/08-build.json) for source, design and pack hashes. Use a fresh data directory for each Tides run. The replay refuses to overwrite an existing quicksave.

To capture the route on a machine with a display, use the same output folder and script path. Godot's Movie Maker captures ten frames per second of game time. Encoding may take longer than the route itself.

```sh
for title in Tides Kiln; do
    XDG_DATA_HOME="$(mktemp -d)" godot --audio-driver Dummy \
        --rendering-method gl_compatibility --write-movie "$out/$title.avi" \
        --fixed-fps 10 --main-pack "$out/$title.pck" --script "$walk"
done
```
