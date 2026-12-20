# Keep a promise about your game

The **Walk** and **Landings** examples cover [multilevel player routes](LEVEL_ROUTES.md).

Open **Project → Game checks** or type `Review game checks.` in **English** and select **Preview**. In focused editing, choose `Use full editing.` first. Write one expectation per line. This works offline.

## Start on an empty sky

```text
Check the world.
Keep exactly 1 zone.
Keep at most 20 props.
```

Select **Run checks** or press Ctrl or Cmd + Enter. Grove tests the saved world. The current list remains a draft. Select **Save checks** to publish that list beside the project, then **Back to scene**. Later, enter `Run game checks.` in English to test the saved list against the current saved project.

The **+ Prop budget** shortcut uses the current number of props across all scenes, with a minimum of one. Use **+ Add goal** for an existing goal and adjust the deadline to suit your design. Type a quest stage directly if you need one. See [available checks](GAME_CHECKS.md) for the full vocabulary.

## Catch a failure

For a three-scene exercise, begin with an empty project and apply the [Return Signal plan](PLANNING.md). Open **Game checks** and replace the list with these lines.

```text
Check the world.
Expect a lantern named Sol in Grove.
Keep at most 12 props.
Complete Return Signal within 1 second.
```

Run the list. The player cannot reach the first gate within one second. The result shows the failed request, the reason and how far the player moved. Choose **Line 4** to select the relevant text and change `1 second` to `60 seconds`. Run again. The player can now reach both destinations and return home. Check the route and elapsed game time before saving.

A failing check can be useful when tracking a regression. Choose **Save checks** and then **Save anyway** to keep a deliberate failure. Invalid instructions cannot be saved. **Stop test** or Esc cancels a running check. Leaving unsaved edits requires a second choice, **Discard edits**.

## What gets saved

The list lives in `world/checks.txt` beside `world/game.json`. Saving writes the tested text and leaves game content, game saves and world undo history alone. The list applies to the project. Replacing or importing a different game in that project may require new checks.

A change to either file invalidates the pending save. Copy your unsaved instructions, close the panel, reload the world if necessary and reopen **Game checks**. Review what changed before testing again. The panel checks the saved revision before and after a run and verifies it again when publishing.

Tests check supported rules, scene records and player movement. They cannot determine if a game is enjoyable or if a successful interaction looks right. The travel clock measures simulated time. Use a rendered hardware test for frame rates.

The [Studio test](../tests/checks_studio_test.gd) constructs this example in a disposable folder. It exercises a failed and a successful run, explicit publication, reopening, cancellation, stale changes, file size limits and an empty project.

