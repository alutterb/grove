# Borrowed Sun

A flower opens when you keep it company. Touch it too early and the garden changes color, but the blossom closes as you walk away. Give it time to open first, and its pollen reaches all seven pots.

## Play the garden

In a fresh copy of Grove, paste the complete [garden request](../examples/components/garden.txt) into **English**. Choose **Preview**, inspect the proposal, **Apply** and **Play**. The request builds the flowers from named parts and describes their behavior, appearance and tests in the same edit. The game runs without a model.

1. Walk toward the middle flower, Honey, using **W**. Stop about three meters from the pot. Watch the short green petals rise into an orange crown.
2. After about two seconds, point at Honey and press **E** once. The blossom bobs. Its colors turn cool. Step back with **S** and watch the other pots awaken one by one.
3. Approach the next flower to the right, Larkspur. Press **E** to bring back the day colors. Step back. The entire row stays open.

The blue hour changes the flowers’ materials. The sun in the sky stays put. Once pollen has been shared, the row remains in bloom for that playthrough. Start a new game to try a different first flower.

## Change just one flower

In the editor, try this separate edit.

```text
Tune rate on Peony to 0.15.
```

Walk up to Peony, just left of Honey, before pollinating anything. It now takes about seven seconds to reach full bloom. Honey still takes about a second and a half. Undo the edit to return Peony to its original rate of 0.77 per second.

For contrast, preview this edit to the shared definition.

```text
For Daydream set tick bloom = 0.
```

It prevents all seven flowers from opening. The first saved test expects the flower to reach full bloom after 40 ticks at a distance of two meters. The component lab reports the actual value of zero. Discard the edit to keep the accepted design.

## What the behavior stores

Each flower has its own growth, pulse, pollen timer and color transition. Two shared flags carry information across the whole garden.

| Event | Consequence |
| --- | --- |
| Come within 3.55 meters | Only flowers within reach of this growth radius open on their own. |
| Leave before sharing pollen | A flower loses 0.18 growth per second until it returns to rest. |
| Use any flower | `moonlight` toggles for all seven pots. Each flower eases into its new palette. |
| Use a flower at least 95% open | `pollinated` stays true. Each distant plant begins growing after its own delay. |
| Change the shared behavior | All seven pots use the revised rule. Their local parameter overrides remain independent. |

The [formulas](COMPONENT_FORMULAS.md) compile into a GDScript event handler and a spatial shader. The shader uses the mesh’s height and radial distance from the flower center to separate the leaves, petal layers and pollen. It changes visible vertices without moving collision.

## Reproduce the trial

Run these commands from the project directory with Godot 4.8 in a POSIX shell. Use a new output folder for every build. The first command after setup compiles the English, checks a local edit and a deliberate regression, exports the unchanged game and reopens it before packing. The keyboard probe launches that standalone pack, walks between two flowers and records how the entire row responds. It never sets a player position or flower state.

```sh
garden="$(mktemp -d)"
probe="$PWD/docs/measurements/garden_trial.gd"
godot --headless --script "$probe" -- --build "$garden"
godot --headless --fixed-fps 60 --main-pack "$garden/Borrowed-Sun.pck" --script "$probe"
```

For the playable version, run `godot --main-pack "$garden/Borrowed-Sun.pck"`. The editable copy is `Borrowed-Sun.json` in the same folder.

For a recording on a desktop with an active display, run the following command.

```sh
godot --rendering-method gl_compatibility --audio-driver Dummy --resolution 1280x800 \
  --write-movie "$garden/garden.avi" --fixed-fps 20 \
  --main-pack "$garden/Borrowed-Sun.pck" --script "$probe"
```

The final `GARDEN` line contains the checks, event positions and frame numbers. The build reports hashes of the English, generated script, shader, editable world, player pack and probe. Frame numbers depend on the recording rate. A fixed-rate recording does not measure real-time performance.
