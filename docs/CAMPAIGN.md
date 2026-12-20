# Campaign tools · Checkpoints 05A and 05B

See [World rules](WORLD_RULES.md) for timed outcomes, trade, witnesses and group relationships.

The same game can have one scene and no characters, or many regions with conversations, player choices and persistent state. Saves, localization and authored facts are optional data. Diagnostics run on a copy. **Apply** is the point where a proposed design becomes playable.

## Start with the playable example

Open **Project → Campaign brief · Signal Atlas** to preview the [English source](../examples/signal_atlas.brief.txt). Inspect **Check campaign settings**, then **Audit campaign**. Choose **Review changes → Apply** when ready to replace the active world. Export the current world first if you want a separate copy.

In **Play**, press **Esc**. Choose **Dialogue language** for Spanish subtitles. Under **Named saves and autosaves**, use **Before departure**. Back in play, speak to Pia with **E**. The second response lets you wait. The first response changes what Pia says on your next visit and opens the passage behind her. Cross the gate and activate the beacon. Restore **Before departure**, then restore the latest automatic save. Compare your location and whether you already promised to help.

The example uses both languages with the original English recording. Two prepared clips ship with the project. New recordings need local FFmpeg with Flite. You can work entirely in subtitles by selecting silent dialogue.

## Direct changes in English

After applying Signal Atlas, select **English** with the specialist set to **Auto**. Preview a batch like this one.

```text
Rename save slot 1 to At the harbor
Keep 4 autosaves
Autosave every 90 seconds
Autosave on travel
Set dialogue language to es-MX
Translate choice "I want to listen." of Crossing into es-MX as "Voy a escuchar."
```

The regional profile inherits other Spanish subtitles. The original choice still performs the same action. Changing a slot’s label keeps its number. To carry progress forward after editing, review **Keep compatible saves** before applying. For supported edits and recovery behavior see [Saves](SAVES.md), [Migration](MIGRATION.md) and [Dialogue localization](LOCALES.md).

## Trace a story detail

Type `Find facts about harbor` by itself in **English**. The result names the sign that supports the place name and where the fact is used. Follow either link to inspect the corresponding record. Try `Set the text of Log to "Pia grew up in North Bay."` and inspect the stale-source warning. The existing fact remains unchanged until you approve an edit. After applying the sign change, propose the following in **English**.

```text
Change fact haven to "North Bay"
Confirm source for fact haven
Repair fact haven
```

Check that the area description changed and that unrelated records stayed intact. Use **Undo** to reverse that batch. The [fact guide](LORE.md) covers branches, time windows and unreliable narrators. Only explicitly linked material is repairable. Since 05B, retrieval combines names, aliases and an [offline semantic index](SEMANTIC.md). It can miss paraphrases or contradictions outside the recorded facts.

## Resolve competing suggestions

In **AI team**, a proposal that tries to overwrite a different value for the same field stops for review. When you already know which edit takes precedence, add one priority line. The following example works with a locally configured model on Signal Atlas.

```text
Keep the first proposal for props.log.texture.
@textures props.log: Give the sign a stone texture.
@modeling props.log: Set the scale to 1.4 and change the texture to wood.
```

If both specialists propose different textures, the earlier texture wins and the later scale remains. Switch `first` to `last` to reverse that decision. The review identifies both values. Conflicts on other fields still require a decision. Only explicit specialist assignments accept priorities. Nested material or build objects count as one whole field. Simulation settings use individual paths such as `simulation.rate`. Permissions, world validity and route checks still apply. Each new request can produce different model output, so review the final values before applying. Deterministic tests inject the conflicting proposals and verify exact replay. The live model test changes the autosave timer alone.

## Choose the check that fits the question

| Question | How to run it |
| --- | --- |
| What has to happen first? | Select **Project → Campaign tools → Trace dependencies**, or type `Audit dependencies`. |
| Can a player strand an objective? | Type `Audit deadlocks` or `Audit goal Finish with 2500 states`. Inspect the steps leading to the finding. |
| Can a reward be collected repeatedly? | Type `Audit rewards`. Consider whether the loop is intentional. [Audit limits](AUDIT.md) |
| Can a player physically reach it? | [Run a 3D walkthrough](WALKTHROUGH.md) on a brief, a saved world or a new generated layout. |
| What happens after an unusual sequence? | [Generate seeded sessions and replay them](FUZZ.md). These check logical game state. |
| Can this device draw the world smoothly? | [Capture a rendered route](PROFILE.md). The included measurement used a software renderer and missed both the frame and CPU limits. A hardware GPU result is still needed. |

Inspection commands run alone. In the editor, text commands use the applied world. The review links can inspect the proposed world before applying it. A successful logical route can still be physically blocked. A truncated search leaves uncovered states unknown.

## Repeat play and recovery on one continuing save

With a desktop Godot 4.8 executable on your path, run the short check from the project folder. It walks the player using physics, moves between two locations, speaks to the same person and verifies restored state every other action. Each run creates a temporary save directory and leaves the design untouched.

```sh
godot --headless --fixed-fps 60 --script tools/endurance.gd -- examples/signal_atlas.brief.txt "For 3 laps repeat talk to Pia, choose 1, use main_to_summit, use Beacon, use summit_to_main. Reload every 2 actions." short.jsonl
```

For a rendered, two-hour target run, use a fresh report path on the device you want to qualify. Let the game window retain focus and avoid manual input. This is a repeatable stress route, one part of qualification. A sustained playthrough of a large authored campaign on that device remains separate work.

```sh
godot --audio-driver Dummy --rendering-method gl_compatibility --script tools/endurance.gd -- examples/signal_atlas.brief.txt "For 2 hours repeat talk to Pia, choose 1, use main_to_summit, use Beacon, use summit_to_main. Reload every 2 actions." target.jsonl
```

You can also pass a different `.brief.txt` or `.json` world. Use unique names or stable IDs. Each lap should lead back to its start, with repeatable `talk to`, `choose` and `use` actions. The driver uses one-based visible response numbers. It assumes walkable flat terrain and skips build selection, combat planning and single-use pickups. Choose 1–10,000 laps or a wall duration from one minute to 24 hours. Duration runs finish their current lap. The last line of a completed report includes the outcome, device, elapsed wall time, physics ticks, distance and most recent actions. Interrupted logs may contain only intermediate measurements. Sampled engine memory excludes process and hardware GPU measurements.

The [120-lap report](measurements/signal-atlas-120.jsonl) uses the short command with `120 laps` and a new path. Headless fixed-step play measures action and save continuity. No frames were drawn. A separate [performance report](measurements/avenue-llvmpipe.json) measures real draws on another route.

## Evidence and scope

The [verification report](checks.json) and [tracker](Grove-Progress.html) distinguish checks of the software from target-device performance. The full 05 milestone requires multi-hour play on target hardware and every system’s acceptance test. This release keeps that milestone open.
