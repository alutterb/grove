# Game checks in Studio

Open **Project -> Tools -> Game checks** in the full editor (with no AI connected, you can also enter `Review game checks.` and click **Preview**). If you are in Focused editor, switch to **Project -> Full editor** first. Enter one expectation per line. Game checks run offline without calling an AI model.

See [multilevel player routes](LEVEL_ROUTES.md) for the **Walk** and **Landings** route checks.

## Start on an empty scene

```text
Check the world.
Keep exactly 1 zone.
Keep at most 20 props.
```

Click **Run checks** (or press **Ctrl+Enter** / **Cmd+Enter**). Grove runs your draft list against the saved scene. Click **Save checks** to write `world/checks.txt`, then click **Back** to return to the scene. Later, with no AI connected, enter `Run game checks.` and click **Preview** to run the saved list against your current scene.

**+ Prop budget** inserts the current prop count across all zones (minimum 1). **+ Add goal** picks an existing goal and adds a 60-second completion line you can edit. Type quest stages (`quest.stage`) by hand when needed. See [Game checks reference](GAME_CHECKS.md) for the full vocabulary.

## Catch a failure

In a scene with a playable goal (for example, a scene built from the [Return Signal plan](PLANNING.md)), open **Project -> Tools -> Game checks** and replace the lines with:

```text
Check the world.
Expect a lantern named Sol in Grove.
Keep at most 12 props.
Complete Return Signal within 1 second.
```

Click **Run checks**. The player cannot reach the first gate in one second, so the right panel reports the failing line, reason, and distance traveled. Click **Line 4** to jump to that line, change `1 second` to `60 seconds`, and run again. Check the route and simulated time before clicking **Save checks**.

To keep a known failing check as a regression tracker, click **Save checks**, then **Save anyway**. Grove refuses to save syntax errors. Click **Stop test** or press **Esc** to cancel a running check. Leaving with unsaved edits asks you to confirm **Discard edits**.

## What saves to disk

Saving writes `world/checks.txt` beside `world/game.json` without changing the scene, player saves, or world undo history. Checks belong to the project folder; importing or creating a different scene can break earlier check lines.

If another window alters `world/game.json` or `world/checks.txt` while the panel is open, saving stops. Copy your unsaved lines, close the panel, reload the project, and reopen **Project -> Tools -> Game checks**.

Checks verify supported rules, scene records, and simulated traversal at fixed physics steps; they do not measure visual polish or hardware frame rate.

Run `godot --headless --fixed-fps 60 --script tests/checks_studio_test.gd` (or `python3 tools/verify.py --only checks_studio_test`) to exercise passing and failing checks, saving, reopening, cancellation, stale-file detection, and size limits in a disposable project.
