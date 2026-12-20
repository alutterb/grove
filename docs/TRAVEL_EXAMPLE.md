# Lantern Exchange

Ari takes an amber lantern up the stairs, across a bridge and down a ramp. Neri carries a blue lantern through the passage directly underneath. At **6.8 seconds** they occupy nearly identical positions on a map, four meters apart in the world.

[Watch the 31-second capture](measurements/09-demo/lantern-exchange.webm) · [Read the English design](../examples/travel/lantern_exchange.txt) · [Open the five game checks](../examples/travel/lantern_exchange.checks.txt)

![Ari walks across the wooden bridge while Neri passes underneath](measurements/09-demo/lantern-exchange.webp)

## Try it in Grove

1. Open Grove Studio in a fresh project. Select **English** and enter `Open the Lantern Exchange example.` Choose **Preview**. You can also choose **Project → Route study · Lantern Exchange**. The preview replaces the whole world when you apply it.
2. Choose **Apply**, then enter `Inspect Ari's patrol.` Look for ground-level stops on opposite sides of the raised crossing. Close **Paths** and try `Inspect Neri's patrol.` to see the street-level path.
3. Start **Play**. Stay at the starting point for the first crossing. Then follow the blue lamps through the passage. Use **WASD** to move and the mouse to look around. Leave room for Neri by moving a step to the right. Face the tall gold vase called **Bell** beyond the bridge and press **E** to finish *At dusk*.
4. Back in the editor, enter `Set the walking speed of Ari to 1.8.` Apply and play again. Neri now passes underneath about three seconds before Ari reaches the middle. Undo the change to restore the original timing.

For a quick playthrough from the project directory without the editor, run the [exported pack](measurements/09-demo/Lantern-Exchange.pck) using Godot 4.8.

```sh
godot --main-pack "$PWD/docs/measurements/09-demo/Lantern-Exchange.pck"
```

To import the editable [world](measurements/09-demo/Lantern-Exchange.json), keep `Lantern-Exchange.json.parts` beside its JSON file.

## Use the same technique elsewhere

The bridge and the road overlap in plan view. Specifying elevation zero makes the street explicit. The bridge name resolves to a point at elevation four when you apply the instruction. If you move the bridge, reissue the patrol command to refresh its stops.

```text
Have Ari patrol Crossing then (16.5, 0) at elevation 0 then Crossing then (-16.5, 0) at elevation 0.
Have Neri patrol (0, 9) at elevation 0 then (0, -9) at elevation 0.
```

You specify destinations. The route planner figures out the stairs, landings and ramp. The same approach works for couriers at a station or robots in a warehouse. This example disables combat, inventory, progression and the journal.

Enter `Open game checks.` Paste the [five checks](../examples/travel/lantern_exchange.checks.txt) into the list, then choose **Run checks**. Save them if you want this list to replace the project's saved checks. The patrol checks exercise the actors individually. The simultaneous crossing is tested separately in the exported game.

## What the capture tests

The English design creates 50 props and two actors. The [builder](measurements/travel_build.gd) writes a partitioned world, opens it again and builds a standalone pack. The [observer](measurements/travel_play.gd) runs that pack with a stationary player, hides the HUD and adds a camera. The game simulation drives both characters. The companion MP4 adds explanatory labels, a position diagram based on recorded coordinates and an original score. Those additions appear only in the video.

| Evidence | Result |
| --- | --- |
| [Build report](measurements/09-demo/build.json) | 104 operations. Seven checks, including the export round trip. SHA-256 hashes identify the English source, JSON manifest and pack. |
| [Headless run](measurements/09-demo/headless.json) and [rendered run](measurements/09-demo/rendered.json) | Each run observes 1,860 physics ticks at 60 Hz and checks both models against collision surfaces every tick. |
| First crossing | Tick 407. The actors come within a millimeter horizontally, with 4 m of vertical separation. |
| Round trip | Both reach their starting points by tick 1,715. Over 31 seconds, Ari and Neri walk 109.66 m combined. |
| [Keyboard replay](measurements/09-demo/bell.json) | A separate run uses D, W, A and E to walk the passage, use Bell, complete the goal and open the final note. |

The observer records a position sample every four ticks. Each row in `trace` contains the tick, draw count, Ari's X/Y/Z coordinates and Neri's X/Y/Z coordinates, in meters. The draw count stays zero in the headless run. Both runs agree on all 465 sampled positions rounded to a millimeter.

This tests a compact, authored crossing. It measures foot support at the actor origin and checks the location of the mounted model. It does not evaluate individual foot placement, dense crowds or performance at world scale.

## Reproduce the evidence

Run these commands from `GroveGodot` with Godot 4.8. Use a fresh target directory for each export. A temporary user data directory keeps the Linux test runs separate from your playthrough.

```sh
out=$(mktemp -d)
export XDG_DATA_HOME="$out/player-data"
godot --headless --script tests/travel_example_test.gd
godot --headless --script docs/measurements/travel_build.gd -- "$out"
pack="$out/Lantern-Exchange.pck"
observe="$PWD/docs/measurements/travel_play.gd"
godot --headless --fixed-fps 60 --main-pack "$pack" --script "$observe" -- "$out/headless.json"
godot --headless --fixed-fps 60 --main-pack "$pack" --script "$PWD/docs/measurements/travel_bell.gd" -- "$out/bell.json"
```

To record the observer's view with a graphics display, continue in the same shell.

```sh
godot --audio-driver Dummy --rendering-method gl_compatibility --disable-vsync \
  --write-movie "$out/rendered.avi" --fixed-fps 15 --main-pack "$pack" \
  --script "$observe" -- "$out/rendered.json"
```

For other designs, see [movement commands](TRAVEL_ENGLISH.md) and [route inspection](TRAVEL_STUDIO.md).
