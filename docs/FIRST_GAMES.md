# Your first game in Grove

Each project below aims for a ten-minute exercise from an empty scene to a playable outcome (no human completion times exist yet; the target guides playtesting).

All three games run offline in Godot 4.8 with no AI model, account, or extra downloads. Edit any line before previewing to make the design yours.

| Game | What you build | Instructions | Saved checks |
| --- | --- | --- | --- |
| Tin Orchard | A crafting scene with two ingredients and a press that changes a garden | [tin_orchard.txt](../examples/first_games/tin_orchard.txt) | [tin_orchard.checks.txt](../examples/first_games/tin_orchard.checks.txt) |
| Paper Moon | A short story where one letter leads to two endings | [paper_moon.txt](../examples/first_games/paper_moon.txt) | [paper_moon.checks.txt](../examples/first_games/paper_moon.checks.txt) |
| Bell Sprint | A timed uphill course with a turn, bridge, and restart | [bell_sprint.txt](../examples/first_games/bell_sprint.txt) | [bell_sprint.checks.txt](../examples/first_games/bell_sprint.checks.txt) |

## Build one

1. Open a spare copy of Grove in Godot 4.8 and select **Grove** in the top toolbar. If Grove opens on **Games**, choose **Project -> Built-in world and tools**. If the Welcome guide opens, click **Open empty scene** (or **Back to editor**). To clear an existing scene in this copy, choose **Project -> New empty scene**, then **Apply**.
2. Confirm the prompt bar shows `No AI · offline commands` (if a model is active, click **AI setup** and choose **No AI (offline)**). Copy one instruction file into the prompt box, keeping line breaks, and click **Preview**.
3. Review the title, objects, and rules in the diff. Click **Discard** to adjust the text, or **Apply** to save.
4. Click **Play** and follow the route below. Move with **WASD**, sprint with **Shift**, and look with the mouse (or **Left/Right** and **Page Up/Down**). Press **E** when the object prompt appears; step closer if out of reach.

### Tin Orchard

Collect **Drizzle** on the left and **Noon** on the right. Face **Press**, press **E**, and press **1** to craft Rain and Sun into a Pear. Close the recipe panel with **Esc**, then use the fluted urn **Heart** to change its finish and trigger the completion note. Press **I** to open your inventory.

### Paper Moon

Walk to **Orla** and press **E**. Press **1** to send the letter home or **2** to fold it into a moon. Close the reply with **E** and talk to Orla again to see the follow-up react to your choice. Press **J** to read the journal. Start a new play session to try the other ending.

### Bell Sprint

Use **Go** (the console on your left). Run up the ramp, turn right at the top, cross the bridge, and use **Bell** on the far deck within 14 seconds. Hold **Shift** to sprint. If time runs out, return to the start and use **Retry** (the lantern on the right).

## Edit one object or rule

Stop the game with **F8**. Select **Press**, **Ink**, or **Go** in **SCENE**, depending on the game. Enter `Color it purple.` and click **Preview**. Confirm the diff lists one color change on that prop. Try **Discard**, then repeat and click **Apply**. Reopen Grove to verify the color saved.

To edit a rule in Bell Sprint, enter `Give Ring a deadline of 20 seconds.` Leave the existing 14-second check in `bell_sprint.checks.txt` if you want to verify the original run speed.

## Save checks and export a pack

1. Open **Project -> Tools -> Game checks**. Paste the matching check file, click **Run checks**, review each result, and click **Save checks**. Checks live in `world/checks.txt` beside `world/game.json`; replace them if you switch games in the same copy.
2. To test failure detection in Tin Orchard, change `Keep exactly 3 items.` to `Keep exactly 2 items.` and run checks again. Restore `3`, rerun, and save.
3. Choose **Project -> Export JSON...** to save an editable copy of the scene (copy `world/checks.txt` alongside it if you want to keep your checks). Choose **Project -> Build playable pack...** to build a `.pck` file, then launch it with Godot:

```sh
godot --main-pack "Tin Orchard.pck"
```

Keep the source project for further edits. If an offline command fails to parse, read the reported line number, restore that line, and adjust one phrase at a time. For free-form prompts, connect a model in **AI setup** ([ChatGPT, Claude, or Gemini](CP10-AI.md) or [local models](MODELS.md)).

[Run a playtest study](PLAYTEST.md) · [Game checks reference](GAME_CHECKS.md) · [World rules](WORLD_RULES.md)
