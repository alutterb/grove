# Your first game in Grove

The ten-minute challenge is to start with an empty sky and reach a playable outcome in **one** of these games. The time is a target for a guided exercise. No human completion times have been measured.

These projects use the built-in **English** mode and ordinary Godot 4.8. They require no model, paid service or downloaded assets. Each starts from a blank project. You can change any instruction before previewing it.

| Pick one | What you will build | Instructions | Saved checks |
| --- | --- | --- | --- |
| Tin Orchard | A crafting game with two ingredients and a machine that changes a garden | [tin_orchard.txt](../examples/first_games/tin_orchard.txt) | [tin_orchard.checks.txt](../examples/first_games/tin_orchard.checks.txt) |
| Paper Moon | A story in which a single letter leads to two endings | [paper_moon.txt](../examples/first_games/paper_moon.txt) | [paper_moon.checks.txt](../examples/first_games/paper_moon.checks.txt) |
| Bell Sprint | A timed uphill run with a turn, bridge and restart | [bell_sprint.txt](../examples/first_games/bell_sprint.txt) | [bell_sprint.checks.txt](../examples/first_games/bell_sprint.checks.txt) |

## Make one

1. Open a spare copy of Grove in Godot 4.8. Choose **Grove**. If a guide opens, return to the editor. If you already see an empty sky, keep it. **Project → New empty sky → Apply** replaces the working game in this copy.
2. Select **English** and **Auto**. Copy one instruction file into the request area. Keep the line breaks. Press **Preview**.
3. Review the changes. Compare the title, objects and rules to your idea. To revise, choose **Discard**, edit the text and preview again. **Apply** saves the design.
4. Choose **Play** and follow the matching route below. Use **WASD** to move and the mouse to face objects. **Left/Right** and **Page Up/Down** also turn and tilt the camera. Press **E** when the intended name is visible. If a target is out of reach, move closer.

### Tin Orchard

Collect **Drizzle** on the left and **Noon** on the right. Face **Press**, use it, then press **1** to combine Rain and Sun into a Pear. Close the recipe panel with **Esc**. Use the fluted urn **Heart**. Its finish changes and a note describes the orchard singing. **I** opens your inventory.

### Paper Moon

Walk toward **Orla** and press **E**. Choose **1** to send the letter home or **2** to fold it into a moon. Close the reply with **E** and speak to Orla again. The follow-up remembers your decision. Use **J** to read the journal. Start a fresh play session for the other ending.

### Bell Sprint

Use **Go**, the console to your left. Run up the ramp and turn right at the top. Cross the bridge and use **Bell** on the far deck within fourteen seconds. Hold **Shift** to sprint. If the clock runs out, return to the start and use **Retry**, the lantern on the right. The success note confirms a clean run.

## Change just one thing

Stop the player. Select **Press**, **Ink** or **Go** in the scene list, depending on the game. Enter `Color it purple.` and preview. Look for a single change to that prop. Try **Discard**, then repeat and choose **Apply** if you like it. Reopen Grove and confirm the color was saved.

For a rule change, try `Give Ring a deadline of 20 seconds.` in Bell Sprint. Keep the existing fourteen-second walking check if you want to preserve the original route speed. That check measures the walk. The full keyboard exercise also starts the clock, misses it, retries and interacts with the bell.

## Keep the game working

1. Choose **Project → Game checks**. Paste the matching check file. Run it, review each result and choose **Save checks**. The checks live beside the design. Replace them if you switch games in this copy.
2. For a reproducible failure, change `Keep exactly 3 items.` in Tin Orchard to `Keep exactly 2 items.`. Run again. Restore **3** and rerun before saving. This changes the expectation only.
3. Use **Project → Export current world** for an editable JSON copy. Save the checks separately. Choose **Project → Build playable pack** to create a separate `.pck`. Launch the pack with the Godot executable, substituting your saved filename.

```sh
godot --main-pack "Tin Orchard.pck"
```

The pack runs in Godot. Keep the source project for further edits. If English rejects a command, read the line number, restore the original instruction and change one detail at a time. For broader wording you can configure a [model specialist](MODELS.md).

[How to run a study](PLAYTEST.md) · [More game checks](GAME_CHECKS.md) · [Working with game systems](WORLD_RULES.md)
