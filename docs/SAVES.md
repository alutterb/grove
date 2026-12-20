# Named saves and recovery

Every project has **F5** for quicksave and **F9** for quickload. To offer players separate manual checkpoints and rotating autosaves, enter this in **Brief**, review the changes and apply. If an existing campaign should continue, choose **Keep compatible saves** before applying.

```text
Name save slot 1 Dawn. Name save slot 2 Dusk.
Keep 3 autosaves. Autosave every 2 minutes. Autosave on travel.
```

In **Play**, press **Esc** and choose **Named saves and autosaves**. Save to Dawn, play a little further and replace Dawn. **Load** returns you to the latest checkpoint. **Recover** opens its previous copy. Loading a file leaves the disk copy intact. Choose a different manual slot to keep both branches.

Named slots appear in authored order. Automatic slots show the newest first. Each valid entry shows the location and UTC save time. The build and defeat screens allow loading. Manual writes are available from pause. The quicksave remains separate from all of these slots.

## Configure a project

Use any one of these commands in **English**, or put several in a brief. No gameplay module is required.

| Request | Result |
| --- | --- |
| `Add a save slot named Before the race` | Append a named slot. Use up to six distinct labels of 1–32 characters each. |
| `Rename save slot 1 to Harbor` | Change the label while keeping the slot number. |
| `Keep 4 autosaves` | Rotate through up to four files. From a fresh configuration this starts a two-minute timer. |
| `Autosave every 45 seconds` | Save during active play. A timer without an existing rotation creates three slots. |
| `Autosave on travel` | Save on arrival through a portal. This also resets the timer. |
| `Disable timed autosaves` | Keep travel saves and existing files available. |
| `Disable autosaves on travel` | Stop the travel trigger. |
| `Disable autosaves` | Stop both triggers and hide the rotation. |
| `Reset save settings` | Return to quicksave and its backup. |

The timer counts active gameplay seconds. Pausing and dialogue suspend it. Loading restarts the interval. The game clock can be frozen or accelerated independently. You can have one to six automatic slots. The oldest compatible slot is reused once the rotation fills. Existing files stay on disk when a slot is hidden. Resume with the same slot numbers through a compatible revision to make them visible again.

For a structured plan, supply the whole `saves` field on a `project` operation. The corresponding object for the opening example is shown below.

```json
{"slots":["Dawn","Dusk"],"autosaves":3,"interval":120,"travel":true}
```

The fields default to an empty list, zero slots, zero seconds and travel off. The interval is zero for no timer or 5–3,600 whole seconds. Either trigger requires a positive slot count. To clear the entire setting use `"saves":null` in a project edit. For free-form requests, assign **Continuity** to the world in **AI team** and inspect the entire result.

## Protect progress through revisions

Back up the project and player files before distributing an update. Grove stores numbered files under Godot’s `user://` directory. Their filenames use the fingerprint of the first approved world in the chain, a manual or automatic designation and a slot number. Labels never become paths. The exported game's user directory depends on its title. Keep the title stable across releases if the new pack needs to discover the same files.

An [approved migration](MIGRATION.md) checks the saved revision, remaps records in memory and validates the resulting state before replacing the current session. A compatible revision keeps the same numbered files. An unapproved edit starts a separate set. An older game can recover a compatible backup but cannot use its numbered slot controls to replace a newer incompatible primary.

Grove checks the staged file before committing it. It separately stages and verifies the previous valid copy as `.bak`. If the current file is damaged, use **Recover**. When both committed copies are unavailable, a complete validated staging file can also appear as a recovery option. Partial files are rejected. If every copy is unreadable, restore your independent backup. A single previous copy per slot offers limited rollback. These checks do not protect against loss of the entire device.

The same save data carries quest steps, inventory, flags, relationship scores, actor state, player choices, ammunition, [game script](SCRIPTS.md) variables and the active dialogue line. A resumed line starts again. In-flight shots and unfinished reloads reset.

## Campaign test diary

Run `godot --headless --no-header --script tests/saves_test.gd` from the project root. The test uses a process-specific filename prefix. Its 720 hours represent **simulated game time**. The harness runs 43,200 one-second simulation ticks at one in-world minute per tick, without waiting between ticks.

| Point in the test | What the harness checks |
| --- | --- |
| Departure | Select a custom build, collect an item, equip a weapon, wound one enemy, defeat another and save with an unfinished quest. |
| Each of 30 game days | Advance patrols and faction drift, write 12 timed saves and one travel save, then recreate the state, slot service and simulation. Compare the restored snapshot with the checkpoint. |
| Day 30 | Check 390 automatic writes across three slots, 30 fresh sessions and both faction totals. The departure checkpoint must remain byte-for-byte unchanged. |
| Two approved revisions later | Rename six persistent IDs, revise a slot label and introduce an actor, faction and enemy. Load early and late manual saves and a previous autosave. Complete the quest once and recover the older revision. |
| Separate fault tests | Inject incomplete primary and backup staging files, a damaged header, a truncated primary, an interrupted first save and a blocked write destination. Check recovery and preservation of committed data. |

The campaign runs headlessly against the real simulation and local files. It covers scripted interruptions at specific file boundaries. It does not simulate a hardware power cut, concurrent writers or a continuous month of rendered play.
