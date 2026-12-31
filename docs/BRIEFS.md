# From an idea to a playable district

A brief groups edits into one revision. **Brief** reads structured English offline. **AI team** assigns work to configured models. Offline briefs check routes and replay the steps before preview. AI team shows the proposed edits even when a route is incomplete.

## Make a two-room interaction

Start with **Project → New empty scene → Apply** in a spare project. Use the following paragraph as the input to the [brief command](#preview-a-sample-brief).

> Link Main (oasis) to Studio (industrial). Add a lantern named Signal in Main at (2, 2). Add a console named Mixer in Studio at (0, 1). Add a goal named Warmup: use Signal. Unlock main_to_studio after Warmup. To win, enter Studio then use Mixer.

The first three sentences define travel and objects. The fourth defines a one-step goal. The fifth ties a flag on that goal to a condition on the door. The final sentence adds a second goal. Each object remains editable after **Apply**. For example, select Signal and say `Make it a red sphere named Sun` in **English**. Its identity remains `props.signal`. The goal still works. You can revise its instruction with `Set the label of step 1 of Warmup to "Touch the red sun"`.

### More patterns

| Phrase | Meaning |
| --- | --- |
| `Link Main (oasis) to Port (industrial) to Hill (desert).` | Create missing zones, set the specified styles and connect each neighboring pair both ways. The same syntax works with `Connect`. |
| `Route through Main to Port to Hill.` | Create outward passages. If a required route fails, try adding return travel on the new links, then rerun all logical checks. |
| `Add a goal named Tune: use Dial then enter Port then talk to Pat.` | Ordered steps can mix interaction, zone arrival, conversation, pickup collection and enemy defeat. Targets must exist. |
| `Unlock main_to_port after Tune.` | Set a completion flag and use it as a gate. Avoid circular requirements, such as making access to Port depend on a visit to Port. |
| `To win, enter Hill then use Telescope.` | Create a completion goal called Finish. Completion changes the HUD. Players can keep exploring. |
| `Disable combat, inventory, journal and progression.` | Pin a specific combination of optional systems. This works through the **Game systems** panel as well. |

Use sentences or line breaks. Keep periods inside quoted dialogue. Layout instructions run first. Define other records before referring to them. At most four layout instructions with up to 13 places each fit one offline brief. Prefer familiar short names for automatic IDs. The full [command reference](PHRASES.md) covers lower-level edits. Use **English** for explicit removals, work-in-progress quests, custom portal positions, or deliberately unreachable content.

### Time and movement

Use [the living regions commands](LIVING.md) for schedules, gates, streaming, movement, lighting, clock rate and reputation. **Preview time and movement** advances a private copy of a draft. Start in the initial zone, advance five or thirty seconds and check where the actors finish. **Reset preview** restarts the clock. Leaving this panel also clears the test state. Preview keeps the player at spawn and advances in 0.1-second steps, so interactions and a dense scene should also be checked in Play.

### Direct a conversation

[Preview](#preview-a-sample-brief) the [Night Signal brief](../examples/night_signal.brief.txt) and apply it to an empty project. Mira normally looks curious. She looks worried for Signal, Bruno looks surprised for Reply and Mira smiles for Home. The scene works with all four RPG modules disabled.

Try the following in **Brief** on the applied example.

> Make Mira look curious at 70 percent. Give Signal a surprised expression. Give Reply a worried expression at 60 percent.

Preview and apply. Enter `Review performance for Signal.` separately to inspect Mira’s delivery. In Play, talk to Mira and select **Which way?** before her recording finishes. Bruno takes over while Mira returns to her usual expression. Changing the subtitle language leaves the original English voice intact. The [performance guide](PERFORMANCE.md) explains review controls, [speech alignment](ALIGNMENT.md) covers timing and the [performance trial](PERFORMANCE_TRIAL.md) combines facial animation with body changes and hand-held props.

### Assets, voices and player builds

[Preview](#preview-a-sample-brief) the [Sun Archive brief](../examples/sun_archive.brief.txt). It runs with combat, inventory, journal and progression disabled. Open **Assets and builds** in the preview. Select Vessel to inspect its geometry and material maps or Mina to preview animation clips and audition her lines. Audio preparation can write a local cache even before **Apply**. The saved design changes only when you accept the preview.

After applying, try this revision in **Brief**.

> Twist Vessel by 72 degrees. Set Vessel's roughness to 0.45. Give Mina a brisk gait. Set Mina's voice pitch to 1.1.

Review the changed records and click **Apply**. Choose **Project → Prepare voices** for the new pitch, then **Play**. Ask Mina for Otis’s hint and inspect the vessel. Check that the new shape still leaves a clear path. See [production tools](PRODUCTION.md) for the supported assets and [speech](SPEECH.md) for generating new recordings.

For an example with optional progression and combat, [preview](#preview-a-sample-brief) the [Relay Arena brief](../examples/relay_arena.brief.txt). Compare Pilot and Warden or adjust the starting points. Collect Arc, equip it from the pack and test both enemies. The [build guide](BUILDS.md) also shows how to use the same progression rules in a project without combat.

### What is verified

A goal contributes at most one step per action. Each qualifying completion pays its effects once. Simultaneous rewards use the same eligibility snapshot and roll back together if any fails. Entering a location means arriving through a portal. A collect target identifies the placed pickup.

**Check routes** shows a separate path for every reachable goal or quest stage. A path to one ending may exclude another. The route planner can trade, craft and wait for the next deadline to expire. Other actions take no time in the logic search. The world clock and actors stay at their initial values. Scheduled solutions can be missed and a theoretical route may take too long in play. Use English for that case and test it in Play. The solver has a finite search budget and assumes free movement in a zone, successful combat and valid geometry. A brief with a missing or unverified route is rejected. Every accepted path is replayed from the beginning using the runtime rules. When builds are active, each route starts from one authored preset. Different goals can require different presets. The search skips custom point distributions and assumes victory without checking ammunition, cover or projectile trajectories. Keyboard-driven playtests exercise known layouts. Test new layouts and encounter difficulty in **Play**.

In **Salt Line**, the initial route cannot bring salt back to Ada. The planner adds two return portals, repeats the check and lists that repair in review. It never removes a gate to force success. The return pass is limited to passages created by `Route through`. It can add returns on multiple segments. Check which passages were added.

## Add a local model

Configure [Ollama or a GGUF bridge](MODELS.md) and select **AI team**. The optional model field overrides all roles for that request. Keep it blank to use the model configured for each role. Use the following entry points depending on the task.

**Design a trail from prose.** Start on an empty sky and include the `Trail:` prefix. This optional pattern asks the local director to propose places in travel order, one marker per location and an overall goal. The engine constructs two-way passages and a sequence of marker interactions. Each marker is a normal object. This example ran on a local Qwen model.

> Trail: Build me an exploration puzzle called The Empty Hours. I want to walk from a green orchard to an industrial dock and into a desert. Light a blue lantern in the first area, activate a red console in the second, then touch a gold sphere.

Review the proposed marker names, colors, shapes and order in the preview. Grove keeps the director’s choices.

**Delegate a mixed change.** Select a sign and enter `Rewrite the selected sign so it says "A city of bells." and give it a rust texture.` The director assigns writing and surface edits to the selected prop. Other objects stay untouched. For broader automatic planning, select a zone or begin without a selection. An open-ended director can propose several ordered assignments. This path is experimental, especially with small models.

**Specify who edits what.** Keep the supported English instructions at the top, then put each specialist request on a separate line. This works with records generated in the same draft. Start from an empty project for the following example.

```text
Link Main (oasis) to Dock (industrial). Add a sign named Notice in Main at (-2, 2). To win, enter Dock.
@writing props.notice: Write one mysterious sentence about the ferry.
@textures props.notice: Give it a rusty metal texture.
```

Specialists work on assigned targets and see the previous edits. A specialist with permission to remove a record can propose deleting its assigned target. Review the removal before applying it. Later patches to a field take effect unless you specify a [priority](CAMPAIGN.md). Only the editor can commit the preview.

### Assign a production specialist

The automatic planner for a selected prop chooses Writing, Textures or Modeling. For a specific mesh, physical material, actor rig, voice or tactical change, use explicit assignments with the existing record ID. On an applied Sun Archive scene, submit the following in **AI team**.

```text
@surfaces props.vessel: Set the roughness of this surface to 0.35.
@voices actors.mina: Please set the pitch of this voice to 1.1.
```

To direct a face without rewriting the conversation, use `@acting actors.mina: Make her look curious.` or `@acting dialogue.welcome: Give this line a worried facial expression.` The acting specialist may edit only the expression on that record. A line override follows its current speaker. Every possible speaker of that line needs a rig.

You can also target `@sculpting props.vessel`, `@rigging actors.mina`, or, in Relay Arena, `@tactics enemies.scout` and `@tactics items.arc`. Combine changes to the same field in one request. For example, roughness and tiling both belong to `finish`.

Team mode accepts an explicit `world` assignment for Simulation, Progression, Continuity, Translation, Archivist, Economy, Diplomacy, Partition and Atlas. On an applied Relay Arena scene, try these two independent edits.

```text
@progression world: Set the XP per level to 75 and keep all profiles and perks.
@simulation world: Advance the clock by two game minutes per second.
```

One assignment owns the entire build configuration. If the structured part of a brief already changes builds, finish that edit there or submit a separate team request after applying. Review the prior and new XP thresholds. Reducing the budget or removing a profile can invalidate saved allocations.

## Use the same workflow from a terminal

### Preview a sample brief

Start in a spare copy of Grove with an empty scene. From its project root, run the first command below, replacing `examples/salt_line.brief.txt` with the path to your chosen brief. Review the changes in the JSON output. To save them in the spare copy, run the second command with the same file and replace `HASH_FROM_PREVIEW` with the value of `preview`.

```sh
godot --headless --no-header --script tools/direct.gd -- --mode brief --input examples/salt_line.brief.txt
godot --headless --no-header --script tools/direct.gd -- --mode brief --input examples/salt_line.brief.txt --apply HASH_FROM_PREVIEW
```

In the editor where you want to try the sample, choose **Project → Import JSON...** and select the spare copy’s `world/game.json`. Keep any adjacent `game.json.parts` folder with it. You can inspect the preview and choose **Discard** or **Apply**. Applying replaces the current world, so use **Project → Export JSON...** first if you want to keep a copy.

After applying Salt Line, try a separate edit to Ada.

```sh
godot --headless --no-header --script tools/direct.gd -- --select actors.ada --text "Color it teal" --keep-saves yes
```

For local planning, pass `--mode team` and optionally `--local MODEL_ID`. The CLI returns the data plan, proposed diff and design checks. A second model run may differ and invalidate the approval hash. To preserve the specific proposal, save only the reviewed `plan` object and preview that file via `--role general --ops /path/to/plan.json`. Check it before submitting the new approval hash. You can also apply the original preview directly in the editor.

