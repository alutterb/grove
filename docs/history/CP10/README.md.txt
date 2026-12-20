# Grove Studio · CP10 limited alpha

Build a game one scene, object or rule at a time in Godot 4.8. Begin with an empty sky. Select an object, describe a change, preview it and decide whether to apply it. You can use the built-in English commands offline or connect a model. No game genre is selected for you.

## Get started

1. **Desktop package** — Extract the ZIP for your system and run the launcher next to Files. See [Install](docs/INSTALL.md). **Source** — Import `project.godot` into the standard Godot 4.8 editor and choose the Grove workspace. For standalone games from source, see [player templates](docs/STANDALONE.md).
2. Open the [illustrated guide](docs/CP10-Guide.html) in a browser, or follow [Firefly Grove](docs/WELCOME.md) inside Studio. You can skip the example and choose **+ Object**. Try `Make it a teal lantern named Beacon.`
3. Choose **English → Preview**, then **Apply** and **Play**. The [reference](docs/PHRASES.md) describes what works offline. For open-ended requests, [AI setup](docs/CP10-AI.md) offers an optional ChatGPT plan preview, Ollama or a local GGUF bridge. Only use a cloud model with material you may send to its provider.
4. In English, enter `Build a standalone game.` to [make a playable desktop folder](docs/STANDALONE.md). Test that folder on the target system before sharing it.

| If you want to… | Open |
| --- | --- |
| Restore an edit or bring a CP09 project forward | [Backups and recovery](docs/RECOVERY.md) |
| Understand commercial use and credits | [Creator rights](docs/LICENSING.md) · [MIT license](LICENSE) · [Third-party notices](THIRD_PARTY_NOTICES.txt) |
| Run a first-time creator session | [Testing protocol](docs/PLAYTEST.md) · [Offline worksheet](docs/PLAYTEST.html) |
| Report an issue or contribute | [Support](SUPPORT.md) · [Security](SECURITY.md) · [Contributing](CONTRIBUTING.md) · [Community conduct](CODE_OF_CONDUCT.md) |
| Check what is proven | [Interactive tracker](docs/Grove-Progress.html) · [Ledger](docs/CHECKPOINTS.md) · [Verification](docs/TESTING.md) · [Release trials](RELEASE.md) |

**Release scope.** The unsigned Linux pilot installed and launched a standalone game. Windows and Mac builds need native tests. A real ChatGPT login, independent playtests, physical GPU measurements, signing and public channels remain open. The project is designed for iteration. These experiments do not demonstrate the scale or polish of a large commercial game.

## Let a character find the stairs

Open `project.godot` in Godot 4.8, choose **Grove**, and paste this into **English** in an empty project. Preview the changes, then choose **Apply**.

```text
Build a five-story lodge building named Ray at (0, 0).
Add an actor named Ari on Ray 1.
Have Ari patrol Ray 3 then Ray 5 then Ray 1.
Set the walking speed of Ari to 3.
Start in Main at (-3, 2).
```

1. Enter `Inspect Ari's patrol.` Choose **Preview**. In **Paths**, step through the stops, play the route and switch between Orbit, Plan and Follow. **Play** in the main editor starts the real game. You can save midway up the stairs with F5 and load with F9.
2. In **Project → Game checks**, run `Check the landings.` and `Check Ari's patrol.` on separate lines. Save these checks to catch later changes.
3. Preview `Remove the front door from Ray 5.` Inspect the route before applying. The path breaks at the fifth floor. Discard the preview to keep the doorway. If you move a destination, reapply the patrol to update its coordinates.

Try a daily routine or a reaction in the [English guide](docs/TRAVEL_ENGLISH.md). The offline compiler understands these commands. Your configured [model specialists](docs/MODELS.md#direct-actors-between-floors) can interpret broader descriptions. Checkpoint 09 tests those handoffs with scripted replies. It does not measure the reliability of a live model.

### Watch two paths cross

Open a spare project and enter `Open the Lantern Exchange example.` Preview and apply it, then play. At about seven seconds, Ari crosses above Neri. Change the timing with `Set the walking speed of Ari to 1.8.` and play again. The underlying motion system has no dependencies on a particular genre, story, item system or quest.

[Watch and inspect the runs](docs/Grove-Progress.html#travel9) · [Play Lantern Exchange](docs/TRAVEL_EXAMPLE.md) · [Inspect routes](docs/TRAVEL_STUDIO.md) · [Movement and saves](docs/TRAVEL_SIM.md) · [Clearance](docs/TRAVEL_CLEARANCE.md) · [Routing limits](docs/TRAVEL_SOLVER.md) · [Test the district](docs/TRAVEL.md)

Two playable Godot 4.8 packs are included. The companion examples archive contains both editable worlds and their English sources.

```sh
godot --main-pack docs/measurements/09-demo/Lantern-Exchange.pck
godot --main-pack docs/measurements/09-patrol/Morning-Shift.pck
```


## Build a walkable place

Open `project.godot` in Godot 4.8 and choose **Grove**. The project starts with an empty sky. In **English**, paste the two lines below as one request.

```text
Build a five-story lodge building named Ray at (0, 0).
Start in Main at (0, 2).
```

1. Preview the request and choose **Floors**. Select **Ray 3** or pick 8 m on the elevation diagram. Inspect the stairs and doorway in the cutaway.
2. Choose **Review changes → Apply**. In **English** ask `Set the style of Ray 3 to gallery.` Preview it and apply. The other stories retain the lodge finish.
3. Choose **Play**. You start inside the ground floor facing north. Turn around, leave through the south door and turn toward the stairs. Use **WASD** to move, **F5** to save and **F9** to reload.
4. Open **Project → Game checks**. Paste the two lines below and choose **Run checks**. Save the checks to rerun them after your next edit.

```text
Check the landings.
Walk to Ray landing 1 then Ray corner 1 then Ray landing 2 then Ray corner 2 then Ray landing 3 then Ray corner 3 then Ray landing 4 then Ray corner 4 then Ray landing 5 then Ray 5 within 120 seconds.
```

[Change the tower and copy its English](docs/Grove-Progress.html#tower8) · [Build by hand in English](docs/LEVEL_GEOMETRY.md) · [Connect two objects](docs/LEVEL_ENGLISH.md) · [Inspect floors](docs/LEVEL_STUDIO.md) · [Travel and save](docs/LEVEL_PLAYER.md) · [Check your route](docs/LEVEL_ROUTES.md)

### Try a different design

Start in a spare project. In **English**, preview `Open the Tides example.` or `Open the Kiln example.` and apply. Each replaces the current world. The [two game studies](docs/LEVEL_STUDIES.md) include plain English, editable worlds, keyboard playthroughs and standalone packs. [High Line](docs/LEVEL_DISTRICT.md) is a separate district for testing continuous travel and focused editing at larger scale. All three run with stock Godot 4.8.

```sh
godot --main-pack docs/measurements/08-games/Tides.pck
godot --main-pack docs/measurements/08-games/Kiln.pck
godot --main-pack docs/measurements/08-games/High-Line.pck
```

The deterministic English commands work offline. The optional **structures** specialist accepts broader wording through your configured model. See [the command reference](docs/LEVEL_ENGLISH.md) and [model setup](docs/MODELS.md). This release tested model response handling with fixtures. It does not establish live model fidelity.

## Give one object a new behavior

Open `project.godot` in Godot 4.8 and choose **Grove**. In a fresh project, preview `Open the Orrery example.` in **English**, then apply it. Select the sun and open **Project → Component lab** to inspect its charging rule, generated GDScript, shader and tests. Try **Use object** three times. In the game, move with **WASD** and press **E** near the sun three times before its charge decays.

In **English**, try `Tune power on props.sun to 0.27.` Preview, apply and play again. Three presses can no longer open the gate. The other star keeps its original power. **Undo** restores the earlier version.

For a different mechanic, try `Open the Garden example.` in a second blank copy. The plants respond to distance and time. Both studies are optional. Follow the [component guide](docs/COMPONENTS.md) to start from scratch, or [compare nine recorded runs](docs/Grove-Progress.html#cp7) directly in a browser.

## Keep a change coherent across scenes

Use Godot 4.8 and choose **Grove**. In **English**, preview and apply an edit. Before applying a later change, choose **Review pending impact** to follow the connections it might affect. **Project → Continuity** shows the saved design, decisions and consistency findings. The checks are advisory unless you choose to make them part of a saved test.

For a short tour, open a separate copy of Grove and preview `Open the Rain Organ example.` Apply to replace the empty project with the optional study. You can also find it under **Project → Production study · The Rain Organ**. Send the following as separate requests.

```text
Remember decision first_note about dialogue.note1, props.raingate, props.glassgate: "Only the first note decides which city wakes."
Recall project memory about dialogue.note1.
Trace impact of flags.high1.
Review continuity.
```

Apply the first request to keep a decision. The others only read the project. Next, paste the [eight saved checks](examples/production/rain_organ.checks.txt) into **Project → Game checks** and run both endings. See the [walkthrough](docs/CONTINUITY.md) to break a gate, find the exact blocking step and repair the connection.

- [Compare the six recorded paths and copy the English](docs/Grove-Progress.html#production). The study uses 243 scenes and 48 rounds of revision across a regular structure. It tests production tools. Independent creative review and performance on physical target hardware remain open.
- [Author repeated changes](docs/SERIES.md), [trace dependencies](docs/IMPACT.md), [inspect consistency](docs/CONTINUITY_AUDIT.md) or [rehearse a path](docs/REHEARSAL.md). These work without a model. Optional local models receive relevant design guidance with their requests.
- [Try a smaller project in Studio](docs/CONTINUITY_STUDIO.md), [rebuild the large example](docs/LONG_WORLD.md) or [replay its game and old saves](docs/LONG_PLAY.md). Use `godot --main-pack docs/measurements/06-production/Rain-Organ.pck` for a standalone launch.
- The included [first edition](docs/measurements/06-production/Before.json), [revised edition](examples/production/rain_organ.json) and [53 accepted requests](docs/measurements/06-production/steps/) are available independently of the editor. No model weights or account are required to run the study.

## Build and try a textured doorway

Open `project.godot` with desktop **Godot 4.8** and choose **Grove**. Use the **English** mode. The current world starts empty. To try the six optional designs, enter `Import designs from Studio.zip.` Choose **Preview**, then **Apply**. Use `Show collision of Arcade.` to see the real shape of the gateway.

Try each edit separately. The fluted columns keep their form even when you change the trim.

```text
Apply leather material to the trim of Arcade with seed 18 and tiles 3.
Set the material tiles of part Inlays of Arcade to 4.
Use fitted collision for Arcade at mid detail.
Inspect surfaces of Arcade.
```

[Compare the designs and watch the walk](docs/Grove-Progress.html#surfaces) or run `godot --main-pack docs/measurements/05M-Arcade.pck`. Walk forward with **W**, back up with **S**, then sidestep to a column and try again. The included pack is separate from the project. You can use its [saved world](docs/measurements/05M-Arcade.json) to bring the whole scene into a different project.

![The physical shape in Studio](docs/measurements/05M-overlay.webp)

Follow the [portable design guide](docs/PORTABLE.md) for custom maps, export, transfer and the limits of static collision. See [Studio controls](docs/COATING_STUDIO.md), [English syntax](docs/COATING_ENGLISH.md), [material examples](docs/COATING.md), [physics](docs/FITTED.md) and the [768-placement test](docs/COATING_SCALE.md).

## Design an object in English

Open `project.godot` in desktop **Godot 4.8** and select **Grove**. In **English**, type `Open the design workshop.`. Select Orbit, choose **Send to English**, then **Preview**. Inspect the parts and choose **Apply**. Try the following edits together.

```text
Set the channel of part Blades of Orbit to accent.
Create 12 copies of Orbit named Moons at (-6, 3) in 4 columns spaced 3 meters with seed 8.
Lock the design of Moons 2.
Set the channel of part Blades of the Moons collection to light.
```

Moons 2 keeps its gold blades. The others switch to the light color. The original design stays independent. To start a new family, use `Build a design named Stool at (3, 4) by stacking four slim trim boxes named Legs then a wide body box named Seat.` in a spare blank world.

![Named parts and the selected blades in Studio](docs/measurements/05L-highlight.webp)

Use the [interactive workshop](docs/Grove-Progress.html#artwork) to inspect eight examples, copy their English or prepare a brief for a model. You can [place all eight](docs/measurements/05L-Workshop-Eight.txt) by pasting into **English** in a spare project. The complete set exceeds the shorter Brief limit. To explore the designs without opening your project, run `godot --main-pack docs/measurements/05L-Workshop-Eight.pck`. The [world](docs/measurements/05L-Workshop-Eight.json) and [24 GLBs with a manifest](docs/measurements/05L-models.zip) are also included.

Read the [workshop guide](docs/ASSEMBLY_STUDIO.md), [English instructions](docs/ASSEMBLY_ENGLISH.md), [model trials](docs/ASSEMBLY_MODEL.md) and [scale measurements](docs/ASSEMBLY_SCALE.md). Assembly instructions work offline. Small local models could generate valid shapes while missing the intended design. Check the visual result before making copies.

## Make a collection in English

Open `project.godot` in desktop **Godot 4.8**, select **Grove** and type `Show asset library.` in **English**. The six starter previews do not add anything to your empty sky. Choose a starter or paste the following into English, choose **Preview** and inspect the proposed changes before selecting **Apply**.

```text
Create 12 radios named Echo in 4 columns at (-4, -4) spaced 2.5 meters apart with seed 40 and lagoon palette.
Give Echo 1 the ember palette.
Lock the design of Echo 1.
Give the Echo collection the forest palette.
```

Echo 1 stays red. Eleven radios change to green. Use `Show asset library for Echo 2 at far detail.` to inspect the mesh, or `Export the Echo collection as GLB with all detail levels.` to write a new model archive. Run inspection and export requests separately after applying edits.

![A red radio protected while other designs change to green](docs/measurements/05K-protected.webp)

Explore the [interactive model gallery](docs/Grove-Progress.html#artwork) offline. The earlier collections tab includes 12 editable designs, with a [complete English brief](docs/measurements/atelier.brief.txt), a [separate world](docs/measurements/05K-Studio-Twelve.json) and [36 exported models](docs/measurements/05K-models.zip). To walk through the example without replacing a project, run `godot --main-pack docs/measurements/05K-Studio-Twelve.pck`. To edit it, use **Project → Import world** in a spare copy. The example has no game objectives.

The first generator covers **cabinets, radios and plants**. Its supported English patterns run locally. Seeds change construction details within a family. You can change its five colors, placement and distance detail, lock a recipe and attach gameplay through ordinary object edits. Existing game genres and modules impose no requirements. Each solid gets a single box collider. The design workshop extends these generators with user-defined static assemblies.

Read the [English controls](docs/ATELIER_ENGLISH.md), [Studio guide](docs/ATELIER_STUDIO.md), [GLB export guide](docs/ASSET_EXPORT.md), [large collection test](docs/ATELIER_SCALE.md) and [evidence and limits](docs/ASSET_PRODUCTION.md).

## Check your game in English

Open `project.godot` in **Godot 4.8**. In **Grove**, choose **Project → Game checks** or type `Review game checks.` in English. On a new project, try these lines.

```text
Check the world.
Keep exactly 1 zone.
Keep at most 20 props.
```

Choose **Run checks**, then **Save checks**. Type `Run game checks.` after changing the world. Edit the list when you intentionally expand the design. Checks live beside your game in `world/checks.txt` and leave your scene and undo history alone.

The [starter checks](docs/Grove-Progress.html#starter-checks) give you four tested lines for each of Grove’s 14 examples. Choose a project in the tracker to see the exact checks, what Godot observed and which line caught a renamed object. Plain text copies are in [docs/checks](docs/checks/).

On the optional three-scene trip below, add `Expect a lantern named Sol in Grove.` and `Complete Return Signal within 60 seconds.` Remove the one-zone check first. Try one second to see Grove identify a failure.

![Testing a one-second trip in the saved project](docs/measurements/05J-checks-failed.webp)

The [English reference](docs/GAME_CHECKS.md) covers locations, budgets and player goals. The [testing guide](docs/CI.md) explains how to run the same checks outside Studio, investigate a failure and opt into automatic tests on a private Git host. No model or account is needed.

## Plan a trip and let Godot test it

1. Open `project.godot` in **Godot 4.8**. From the **Grove** tab choose **Project → Plan & test · Return Signal**. This fills an editable paragraph. It leaves the project untouched.
2. Click **Plan & test**. Grove resolves the names, places the requested objects and proposes two return passages. Select **Playtests** to see the player’s route.
3. Choose **Revise** and change the time limit from 60 seconds to 1 second. Test again. The failed trip blocks **Apply**. Restore 60 seconds, review **All changes**, then apply and try **Undo**.

![Reviewing the player’s route before saving](docs/measurements/05J-played.webp)

[Watch the recorded run](docs/measurements/05J-return.webm) or [write your own paragraph](docs/PLANNING.md). The offline planner understands supported English commands. Optional **Plan + local AI** can interpret short tours and delegate named jobs to specialists. [Check the limits and measured outcomes](docs/PLAN_LIVE.md) before using it on a large project. You can use the same tools for exhibitions, puzzles or other designs.

## Give a spoken line two different performances

1. Import `project.godot` in **Godot 4.8**. Choose **Grove → Project → Voice study · Night Signal** and **Apply**. Export your work first if you already have a project open.
2. In **English**, enter `Review performance for Signal.` and click **Preview**. Play the line, pause, then step through the sounds. Mira closes her lips on the B in “bells”.
3. Choose **Direct this line in English** and replace the proposed sentence with `Give Signal a surprised expression at 85 percent.` Select **Preview** and review the performance before applying. Listen for the same voice and watch Mira’s eyes. Use **Undo** to restore the first take.
4. Press **Play** and interact with Mira using **E**. Speak to her again after the rescue. Launch the original sample separately with `godot --main-pack builds/Night-Signal.pck`.

![Mira delivering Signal in the Godot performance inspector](docs/measurements/05J-worried.webp)

The example uses the same general actor and dialogue settings available in a blank project. You can set [expressions and intensity in English](docs/PERFORMANCE.md) for any of the built-in humanoid rigs. The nine bundled English clips include their [sound timings](docs/ALIGNMENT.md). New voices require local synthesis tools. Subtitles can change language while the original recording plays. See the [movement and speech trial](docs/PERFORMANCE_TRIAL.md) for tested limits.

## Try one live texture change

Open `project.godot` in **Godot 4.8**. On the **Grove** screen, choose **Project → Texture study · Glaze Study** and **Apply**. If a world is already open, export it before replacing it. Press **Play**, keep the center vase in view and press **E**. The vase turns brass while the matching bottle stays blue. For a standalone preview, run `godot --main-pack builds/Glaze-Study.pck`.

![Glaze Study before activating Bloom](docs/measurements/05J-blue.webp)

In Studio, choose **English**, enter `Show texture atlas.` and press **Preview**. The meter follows the camera. The list includes both possible finishes for the vase. Try these changes one at a time, using **Preview → Inspect texture atlas** before each **Apply**.

1. `Set the texture budget to 384 KiB.` Two 128-pixel materials fit. The other objects keep their underlying materials when their tiles are deferred.
2. `Set texture resolution to 64 pixels.` All four active materials fit. Nine objects share them.
3. `Set the texture budget to 1 MiB.` Then `Set texture resolution to 128 pixels.` Play again, with enough room for the extra brass layer.

The [texture guide](docs/TEXTURE_STREAMING.md) covers resolution, range, compression, per-frame uploads and the optional local model. The [Echo Kiln trial](docs/SURFACE_TRIAL.md) shows how the same controls work with travel and saved state. All new projects still open on an empty sky.

## Try motion transfer

Import `project.godot` in **Godot 4.8** and open **Grove**, or run `studio.tscn` with **F6**. The editor starts empty. Export any current world before applying a replacement.

1. Choose **Project → Motion study · First Light** and **Apply**. Type `Compare Ada, Ivo and Sol.` and press **Preview**. Try **Orbit** and **Done**.
2. Enter the following two lines. **Preview** and **Apply**.

   ```text
   Have Ada salute.
   Retarget Ada’s motion to Ivo.
   ```

3. Run `Compare Ada and Ivo.` to see the salute fitted to two body types. Use `Show triangle budgets.` to inspect the cost of each model and the entire zone.

![First Light motion review](docs/measurements/05J-wave.webp)

Follow the [motion guide](docs/MOTION.md) to fit proportions, attach accessories, reduce geometry and set a budget in English. The [Soundhouse trial](docs/MODELING_TRIAL.md) walks through changing a building, actor and interactive prop without breaking the routes or links. Both scenes use the same general tools with the four RPG modules disabled. No model or account is required for these instructions.

## Edit a distant object in English

The fourteen examples and the separate large test world live outside the empty startup project.

1. Choose **Project → Scale example · Weather Archive** and select **Use copy**. The previous world will be replaced. The original sample stays intact. The atlas shows 96 stations.
2. In **English** paste this brief and choose **Preview**.

   ```text
   Cache 3 editor pages.
   Set preview radius to 16 meters.
   Preview up to 12 objects.
   Focus on props.gauge_047_00.
   Make it a gold lantern named Northlight.
   ```

3. Review the instrument in the 3D window. **Apply** saves it. **Undo** restores the gauge. Try `Focus on props.gauge_095_00.` and `Focus on Northlight.` after **Redo**. Your edit keeps the instrument’s underlying ID and chart.

In your own project use `Use focused editing.` and review the conversion if requested. The [focused editor](docs/FOCUSED_EDITING.md) supports one object at a time. `Use full editing.` restores access to other systems. Both modes accept offline English. The [paired memory test](docs/FOCUS_BENCHMARK.md) describes what the new mode saves and what still scales with project size.

## Load a world as you travel

In the full editor, export any current work you want to keep first.

1. Choose **Project → Travel brief · Sky Post**. Select **Inspect world partitions**, click a cell to see its objects and press **Apply**.
2. Switch to **English** and enter both lines.

   ```text
   Set partition size to 8 meters.
   Cache 5 world pages.
   ```

3. **Preview** the new map, then **Apply → Play**. Read the console with **E**, close it with **Esc**, walk uphill with **WASD** and use the arch. Ring the bell in the snow. Watch the page counters as the scenery changes.

For your own project, use `Enable world partitioning.` and `Show partition stats.` in English. The [partition guide](docs/WORLD_PARTITIONING.md) covers the cache, page budget, prefetch, live monitor and model streaming. The optional [Weather Archive](docs/PARTITION_SCALE.md) under **Project → Scale example** has 96 stations, a 20.42 MiB single-file equivalent and a separate playable pack. The [new specialist](docs/PARTITION_LANGUAGE.md) handles free-form storage instructions through a local model.

## Walk through a world you describe

1. Choose **Project → Landscape brief · Ridge House**. Open **Inspect terrain and buildings**. You should see a meadow, a 4 m foundation and a lodge with two entrances. Click **Apply**.
2. Select **English** and enter the following two lines.

   ```text
   Set the doorway width of Haven to 3.6 meters.
   Set the biome of Main to snow.
   ```

3. Choose **Preview → Inspect terrain and buildings**. Select Haven, then **Frame** to inspect the cutaway. **Apply → Play** puts the roof back on.
4. Move with **WASD**, look with the mouse and press **E** at the gold lantern. Close the note with **Esc**, walk up the hill and use the copper vessel beyond the partition. Watch the keeper cross the room.

[Build a different world](docs/WORLD_BUILDING.md) or [read the complete English brief](examples/ridge_house.brief.txt). The terrain, building and detail systems work independently. Try [three scoped AI roles](docs/SITE_ROLES.md) for free-form phrasing with a local model.

## Change a rule and play the result

1. Choose **Project → Crafting puzzle · Prism Garden**. The lower pane contains the entire [English brief](examples/prism_garden.brief.txt). In **Inspect world rules**, find Iris’s memory, the kiln recipe, the deadline and the two groups. **Apply** replaces the current world with this sample. Export your world first if you already have one to keep.
2. In **English** enter `Give Bloom a deadline of 6 seconds.` Click **Preview → Inspect world rules**. Check that the time changed and the price stayed at two petals. **Apply → Play** starts the revised game.
3. Use **WASD** to move and **E** to interact. Take the satchel in view of Iris, turn left and talk to her. Press **1** twice to buy two shards, then **Esc** to leave. Turn right, use the kiln and press **1** to craft a prism. Menus pause the countdown. Standing still in the world uses time.
4. Press **Esc** to leave the kiln. Approach the copper flower and use **E** before time expires. Missed it? Use the gold Retry lantern, then the flower. The two groups form an alliance and the flower turns jade. Press **J** to inspect the groups and Iris’s response.

Try changing what Iris witnesses or which events trigger the timer. The [world rules guide](docs/WORLD_RULES.md) gives examples, explains save compatibility, and lists the test evidence. For free-form requests, [configure a local model](docs/MODELS.md). English and Brief modes recognize a supported grammar offline.

## Test a campaign

Import `project.godot` in desktop **Godot 4.8** and open **Grove**. Signal Atlas demonstrates the earlier campaign tools.

1. Choose **Project → Campaign brief · Signal Atlas**. Click **Check campaign settings**. Read the two slots, automatic save policy and alternate line. Open **Inspect facts** to trace a place name to its source.
2. Choose **Campaign tools → Audit campaign** to review logical routes. Click **Review changes → Apply** if you want to replace the current world with this sample. Export an existing project first if you want a separate copy.
3. In **Play**, press **Esc**, click **Dialogue language** to switch to Spanish and save in **Before departure** under **Named saves and autosaves**. Resume, face Pia, press **E**, choose **1**, then talk to her again. The new subtitle reflects your promise. The voice uses English.
4. Go through the gate behind her and use the beacon. Restore the pre-departure save or the arrival autosave and compare the state of the gate.

See [Campaign tools](docs/CAMPAIGN.md) for English edits, role priorities, automated play, evidence and limits. Checkpoint 5 is in progress. Multi-hour hardware qualification and the remaining system criteria are open.

## Try the asset tools

Import this folder’s `project.godot` in desktop **Godot 4.8** and select **Grove**. You can start with **+ Object** or preview one of fourteen examples. Export your current world first if you want to keep it separately.

1. Open **Project → Voiced scene · Sun Archive**. Read the brief, choose **Apply**, then inspect **Project → Assets and builds**. Select Vessel to see its geometry and material maps, or Mina to try her animations. **Play**, speak to Mina with **E**, choose **1**, then inspect the central vase. The scene works with all four RPG systems off.
2. In **English**, try `Twist Vessel by 60 degrees`. Preview the change, apply it and play again. The conversation still changes the finish. **Undo** restores the earlier shape.
3. Open **Project → Combat brief · Relay Arena** and **Apply** to switch examples. Play as either preset or redistribute the starting points. Collect the weapon with **E**, press **I** to equip it and **R** to reload after firing.

[Start building with English](docs/PRODUCTION.md) covers meshes, materials, character animation, voices, builds and tactical encounters. The supplied audio plays offline. Creating new spoken lines needs a local copy of FFmpeg with the Flite filter.

## Try living regions

Import `project.godot` in desktop **Godot 4.8** and open the **Grove** tab. Select **Project → World brief · Tidewatch**. This loads an editable paragraph into the prompt box and proposes a world. Try **Preview time and movement → Advance 5 seconds** for sunrise, then advance 30 seconds to see a shift change. The simulation runs on a copy. **Apply** saves the design at its original starting time. **Play** it, face the console, press **E** and follow the lights north.

To design your own scene from an empty sky, choose **Brief**, paste this paragraph and press **Preview**. Every living region control has a [documented offline command](docs/LIVING.md).

> Start the clock at 17:30. Set clock rate to 5 minutes per second. Enable daylight, navigation and streaming. Set world extent to 128 meters. Add an actor named Pip at (-4, 0). At 17:30 send Pip to Main at (4, -2) to check the lights. At 18:00 send Pip to Main at (-6, 3) to close the station. Add a blue lantern at (4, -3).

Select a character to inspect the times and places on its schedule. Try `Set Pip's speed to 2 meters per second` in **English**. Open **Project → Simulation preview** for an applied design. Thirty seconds of preview always means thirty seconds of play at the chosen clock rate. Use **Check routes** for logic and **Play** for movement, collisions and timing.

## Make a second scene

1. Extract the entire folder to a writable location. In the desktop **Godot 4.8** project manager, choose **Import** and select `project.godot`. Open **Grove** beside Asset Store. If the tab is missing, enable Grove under **Project → Project Settings → Plugins**. For a larger view, open `studio.tscn` and run that scene with F6.
2. Choose **Brief** at the bottom of Grove. Paste the paragraph below, then press **Preview**. The right pane shows the tasks, route checks and changed records. This mode works offline.
3. Click **Check routes** and choose `goal.finish`. Select **Apply** to save the whole set, then **Play**. Use WASD and the mouse to reach the light and press **E**. Go through the portal, then use the console. Press **G** to hide or restore guidance.
4. Stop the game. Select the lantern in the viewport and switch to **English**. Try `Give it a rusty metal texture`. Click **Preview**, **Keep compatible saves**, then **Apply**. **Undo** reverses that entire revision.

> Link Main (oasis) to Lookout (industrial). Add a blue lantern named Guide in Main at (1, 3). Add a console named Receiver in Lookout at (0, 2). Add a goal named Signal: use Guide. Unlock main_to_lookout after Signal. To finish, enter Lookout then use Receiver.

Click **+ Object** for a single placeholder, then describe it in **English** or **Local LLM**. Select **Project → Game systems** to control combat, inventory, journal and progression separately. An empty scene starts with all four off. A game without these features still supports movement, object interaction, goals, travel, saving and loading.

## Choose how to design

| Mode | How to use it |
| --- | --- |
| English | One [supported command](docs/PHRASES.md) per line. Works offline. |
| Brief | A [structured paragraph](docs/BRIEFS.md) with connected locations, optional gates and goals. Replays the logical routes and can add return travel when needed. Works offline. |
| AI team | Use plain language with a local director and specialist models. You can also add explicit specialist requests to a structured brief. Requires [local model setup](docs/MODELS.md). |
| Local LLM | Ask one model to propose a focused change. Select a record and keep Auto on, or pin a role. |
| External | Prepare an inspectable prompt and paste a model’s JSON reply for review. You decide what to share. |

No model files, accounts or paid services are bundled or required for the offline modes. Set the shared game direction with `Set the theme to dreamlike, PS2 graphics, poetic`. The 30 game-design roles, the editor specialist and the component specialist read `grove.agents.json`. Components can introduce original formulas and surface effects on props. Additional event types and engine APIs still require engine work. Models can omit details or misunderstand instructions. Review the actual changes before applying.

## Compare fourteen examples

| Open in Grove | What to look for |
| --- | --- |
| **Project → Voice study · Night Signal** | Compare a worried and a surprised performance, hear the speaker change and review an alternate take. [Read the brief](examples/night_signal.brief.txt). |
| **Project → Texture study · Glaze Study** | Change one shared material in play, control the memory limit and inspect the active tiles. [Read the brief](examples/glaze_study.brief.txt). |
| **Project → Motion study · First Light** | Transfer a gesture, inspect attachments in orbit and simplify one character to meet a zone budget. [Read the brief](examples/first_light.brief.txt). |
| **Project → Travel brief · Sky Post** | Load objects as you climb a canyon and carry a signal to the snow. [Read the brief](examples/sky_post.brief.txt). |
| **Project → Landscape brief · Ridge House** | Climb a hill, enter a lodge and wake a vessel. [Read the brief](examples/ridge_house.brief.txt). |
| **Project → Crafting puzzle · Prism Garden** | Trade, memory, timed recovery and group reactions in one non-combat challenge. [Read the brief](examples/prism_garden.brief.txt). |
| **Project → Campaign brief · Signal Atlas** | A bilingual journey with alternative dialogue, source-linked facts, named saves and an automatic return point. [Read the brief](examples/signal_atlas.brief.txt). |
| **Project → Voiced scene · Sun Archive** | Two curators, an original imported sculpture and a responsive vase. [Read the brief](examples/sun_archive.brief.txt). |
| **Project → Combat brief · Relay Arena** | Two starting profiles, a bolt launcher, cover and flanking. [Read the brief](examples/relay_arena.brief.txt). |
| **Project → World brief · Tidewatch** | A signal overrides a guide’s schedule. Walk across three cell boundaries under a changing sky. [Read the brief](examples/tidewatch.brief.txt). |
| **Project → Faction brief · Crosswinds** | Activate the red console. Sync the blue station or wait until 09:00, then use the gold beacon. Both routes work with all four RPG modules off. [Read the brief](examples/crosswinds.brief.txt). |
| **Project → Puzzle brief · Glass Choir** | Two lights, a clue and two locked passages across three zones. No combat, inventory, quests, progression or characters. [Read the brief](examples/glass_choir.brief.txt). |
| **Project → Delivery brief · Salt Line** | One delivery across three locations. The review shows how Grove detects a missing return route and adds two passages. Speak to Ada before going through the first gate. [Read the brief](examples/salt_line.brief.txt). |
| **Project → Open Last Relay sample** | A larger two-zone RPG fixture with combat, branching dialogue, a side story and three endings. [Read the English source](examples/last_relay.txt). |

**Apply** replaces the active world when opening an example. Use **Project → Export current world…** first to retain a separate copy. On an empty sky, choose a brief and press **Discard** to keep the source in the box for editing. You can reset the game with **Project → New empty sky → Apply**.

## Project files and controls

- **World** opens the searchable hierarchy. **Details** shows the selected object, incoming references and related records. Drag to orbit, Shift-drag to pan, scroll to zoom. **Frame** centers the selection. **Ctrl/Cmd + Enter** previews.
- In play, use **WASD** to move, **Shift** to sprint, the **mouse** to look, **E** to interact, **Esc** for pause, **F5 / F9** to save and load. When enabled, use **I** for inventory, **J** for journal, **Space** or left click to attack, and the visible numbers for dialogue. If the editor intercepts keys, play in a separate window.
- The editable world is `world/game.json`. Keep it in version control together with `world/game.json.parts/` when partitioned. [Export and recovery](docs/PARTITION_STORE.md) explains which files need to travel together. The editor keeps 24 undo steps per session and a disk backup. Player saves use a quick slot and backup in Godot’s user data folder. [Named slots and automatic rotation](docs/SAVES.md) are optional. [Save compatibility](docs/MIGRATION.md) is automatic for edits limited to partition and texture storage settings. Other edits require review. Changes to ID references require explicit remaps. Check physical clearance and story meaning after loading.
- To upgrade from Checkpoints 1 through 07, extract this release to a **separate folder**, back up your original world and player saves, then **Import world or browser Grove JSON…** to preview your earlier `world/game.json`. Original browser projects have [conversion limits](docs/IMPORT.md).
- Use **Project → Build playable pack…** to ship the current game data with its runtime. The bundled packs are snapshots of the examples. Each runs with Godot 4.8 and contains no model or editor configuration. Godot 4.8 stable on Linux was used for testing.

```sh
godot --main-pack builds/Night-Signal.pck
godot --main-pack builds/Glaze-Study.pck
godot --main-pack builds/First-Light.pck
godot --main-pack builds/Sky-Post.pck
godot --main-pack weather-trial/Weather-Archive.pck
godot --main-pack builds/Ridge-House.pck
godot --main-pack builds/Prism-Garden.pck
godot --main-pack builds/Signal-Atlas.pck
godot --main-pack builds/Sun-Archive.pck
godot --main-pack builds/Relay-Arena.pck
godot --main-pack builds/Tidewatch.pck
godot --main-pack builds/Crosswinds.pck
godot --main-pack builds/Glass-Choir.pck
godot --main-pack builds/Salt-Line.pck
godot --main-pack builds/The-Last-Relay.pck
```

Each line launches one example. On macOS, substitute `/Applications/Godot.app/Contents/MacOS/Godot` for `godot` if needed.

## Development and evidence

Open [the tracker](docs/Grove-Progress.html) or **Project → Checkpoint tracker**. The HTML version includes a [texture budget calculator](docs/Grove-Progress.html#calculator) that produces seven English commands you can paste into Studio. The [ledger](docs/CHECKPOINTS.md) retains each verified item and its date. See the [authoring API](docs/AUTHORING.md), [testing guide](docs/TESTING.md) and [test report](docs/checks.json).

```sh
godot --path . res://studio.tscn
godot --headless --no-header --script tools/direct.gd -- --mode brief --input examples/salt_line.brief.txt
python3 tools/ci.py --game-only --output ../my-game-checks
python3 tools/verify.py --scale
```

## Current limits

The runtime supports first-person 3D play on flat ground and editable heightfields. Terrain has one ground height per horizontal position. Stack walkable structures above it for multilevel routes, bridges, tunnels and interiors. The original building command still supports one story and one divider. A worker prepares neighboring cells in memory, and Godot creates the models in batches. Opening a zone, a portal or a save still loads the starting area synchronously. A flat design is limited to 16 MiB. Partitioning supports up to 128 MiB per encoded revision, with a 16 MiB limit per file. Full editing holds the complete design. Focused editing retains the index, shared records and a local prop preview. Applying a focused change still checks every page and needs temporary disk space roughly equal to the object data. The game retains global data, a routing index and mounted objects in addition to the page cache. Navigation accounts for stationary objects, architectural openings and the configured slope limit. Bounded searches may miss difficult routes. Actor activities are labels and travel instructions. A description such as “repair the radio” still needs an authored interaction to change the radio.

The included workloads measure specific behavior in headless Godot. Large campaigns, arbitrary mechanics generated from prose, autonomous navigation between floors and sustained hardware frame rates remain open. See [the runtime limits and tests](docs/TESTING.md).
