# Working with local models

For **Project → AI setup**, model selection, the optional ChatGPT plan preview and Claude or Gemini through the bridge, see [Choose a provider](CP10-AI.md). This page covers the local backends.

You can build, preview, play and save without a model. The offline English commands use documented patterns. A local model interprets more varied wording and proposes world edits in Grove's schema. The installed project contains no weights, access tokens or automatic downloads.

See [Briefs](BRIEFS.md) for **AI team** examples, multi-stage planning, edit boundaries and retry behavior. For the single-specialist example below, open **Project → Open Last Relay sample → Apply**.

## Try a focused edit

1. In the supplied game, switch to the **Glass Basin** zone and select **Drum**. Choose **Local LLM** and **Auto**, then enter `Set texture to rust.`
2. Choose **Preview**. Inspect the proposed change to `props.drum.texture` and apply only if it matches your intent.
3. Return to **Relay 09**, select **Mara Vale** and ask `Set the dialogue to "The lock remembers."` in the same way. The writer edits `dialogue.hello.text`, preserving her choices, rewards and conditions. Shared dialogue nodes affect all speakers that use them.

Choose an actor with an existing opening line or a dialogue record for writing. To add logic or create a conversation, select **Quests** or **General**. Ask for a complete set of linked records in one request, then check the steps before accepting. Automatic role selection uses English phrases. Pin a role when a prompt mixes several tasks or names.

## Option A · Installed Ollama models

Start your existing local Ollama service on loopback port 11434. Enter an installed model tag such as one shown by `ollama list`, or leave the override blank. Grove consults `/api/tags` and calls `/api/chat` with a dedicated system message. It excludes entries marked remote or named as cloud models. An empty override uses the specialist's configured model. With both fields blank, Grove selects the first eligible installed Ollama tag. Choose a chat or instruction model that supports JSON output. A listed embedding model cannot plan a world edit.

## Option B · Separate GGUF files

The optional bridge needs Node.js 22.13 or newer, a compatible native build of `node-llama-cpp` and your own compatible instruction weights. Run in a terminal from the project directory. The install command fetches the optional runtime packages, including the official Claude and Gemini SDKs. Keep the server running during editing.

```sh
cd tools/bridge
npm install
node bridge.mjs --gguf /models/writer.gguf --gguf /models/artist.gguf
```

Use your actual paths. Without `--gguf`, `node bridge.mjs` serves only the [Claude and Gemini routes](CP10-AI.md#use-claude-or-gemini). Each file needs a distinct filename. All specified models stay in memory, and each turn gets a fresh context. Stop any older Grove web server using the same port first. The Godot bridge listens on `127.0.0.1:4389` and accepts only loaded filenames. To test a model once, enter its filename, including `.gguf`, in the model override field. Use the config file below for permanent per-role assignments. No Godot project data is served by the bridge.

## Configure roles

Choose **Project → Open specialist configuration** or open `grove.agents.json` at the project root. The version 2 file defines 31 game-authoring roles plus the [editor specialist](FOCUS_LANGUAGE.md). The latter can propose a lookup, page limit or view setting in Focus. It does not receive the world and cannot modify game records. The [Partition specialist](PARTITION_LANGUAGE.md) can propose storage, cache, prefetch and monitor settings. It cannot choose paths or change the scene. The [world building specialists](SITE_ROLES.md) control terrain, architecture and mesh detail. The [four rules specialists](SPECIALISTS-5B.md) cover the economy, diplomacy, actor decisions and objective deadlines. If you customized an earlier file, keep the supplied entries and transfer your instructions and model choices one role at a time. The browser prototype's version 1 file targets a different world format.

Each role has exactly four fields. Set `provider` to `ollama` or `gguf`, `model` to an installed tag or loaded filename, `system` to the role's brief and `permissions` to a nonempty subset of its original grants. For example, the following entry replaces only `agents.writing`.

```json
{
  "provider": "gguf",
  "model": "writer.gguf",
  "system": "Write spare lines for a desert radio drama. Let concrete details carry the threat. Preserve quoted lines exactly.",
  "permissions": ["text"]
}
```

For `agents.textures`, set `provider` to `gguf` and `model` to `artist.gguf`. Leave its existing system prompt and surface permission. Clear the override to use these assignments. Grove reads settings on each request. Keep credentials and private information out of creative instructions.

| Specialist | Maximum editing scope |
| --- | --- |
| Writing | Dialogue and prop text, or the description of a zone, item or quest |
| Textures | Basic prop texture and tint, actor or drone tint |
| Modeling | Prop kind, name, scale, rotation, basic texture and tint |
| Level | Zones and props, actor position and elevation, drone position |
| Gameplay | Actors, props, items, factions, dialogue, quests and goals |
| Animation | Actor patrol waypoints, including elevation |
| Lighting | Theme and zone style |
| Quests | Goal, quest, dialogue, item and faction records, actor or prop dialogue links and prop conditions |
| Combat | Enemy and item records |
| Simulation | Project simulation controls, or one actor’s speed, schedule and reaction, or one faction’s links and hourly drift |
| Sculpting | One prop’s `mesh` recipe or the dimensions of an imported model |
| Surfaces | One prop’s `finish` recipe, including material maps and texture coordinates |
| Rigging | One actor’s `rig`, including proportions, gait and gestures |
| Acting | The `expression` field of one rigged actor or one dialogue line, including mood and intensity |
| Voices | One actor’s `voice` profile, pitch, speed and volume |
| Progression | Project `builds` including skill budgets, XP thresholds and perks |
| Tactics | One enemy’s `tactics` or one weapon item’s `weapon` settings |
| Continuity | Project `saves` policy only. It cannot read or overwrite player save files. |
| Translation | Project `localization` or the selected dialogue record’s translations and variants. |
| Archivist | Project `lore` with source fingerprints derived locally. Use English for repairs spanning dependent records. |
| Terrain | Selected zone’s terrain, including elevation features, paint and slope |
| Architecture | Selected walkable building’s construction settings |
| Structures | Prop records and the player’s start zone, position and elevation |
| Detail | Selected procedural prop’s mesh detail distances |
| Economy | Project trade and crafting settings in `exchange` |
| Diplomacy | Project faction relationships and their consequences in `diplomacy` |
| Residents | One actor’s `mind` settings for memory and reactions |
| Deadlines | One goal’s `timer` |
| Partition | Project world-page settings in `partition` |
| Atlas | Project texture streaming settings in `textures` |
| General | The nine record tables and project settings, subject to validation |
| Focus | Editor-only search, view and preview controls in [focused editing](FOCUS_LANGUAGE.md) |

Selecting an individual record restricts Writing, Textures, Modeling, Animation and Combat to one patch. A selected zone acts as context for new objects. Clear the selection or choose General when creating multiple records. For longer edits, the planner sees the project theme, relevant named records and a bounded sample of local context. The final graph check runs against the full project. The validator cannot infer the author's intent. A valid choice may still make a quest impossible to finish.

## Design walkable spaces

Choose **Structures** for multistory buildings, rooms, stairs, ramps, tunnels, bridges, decks and elevated placements. The [structure language guide](LEVEL_ENGLISH.md) shows examples and the JSON reply format. The specialist uses `agents.structures`. Its `props` permission covers prop records, including portal arrival elevation. Its `landings` permission covers `start`, `spawn` and `spawn_elevation`. A selected prop supplies context for commands such as “disable its windows”. A multirecord design can also refer to other props by name. Review all affected records before applying.

## Direct actors between floors

Try the [multilevel English example](TRAVEL_ENGLISH.md) first. With Ari and Ray in the scene, use **AI team** for this edit.

```text
@level actors.ari: Place Ari on Ray 3.
@animation actors.ari: Have Ari patrol Ray 3 then Ray 5.
@simulation actors.ari: When alert is true send Ari to Ray 1 for Respond.
@residents actors.ari: Give Ari a goal named Sound with priority 5 when music is true to Ray 3 for Observe.
```

For one specialist at a time, select Ari and enter just the request in **Local LLM**. Enable simulation first through English with `Enable simulation.` when the project has no simulation settings. The four roles in this example share named walkable centers as context when needed. The context lists up to 24 surfaces, prioritizing names mentioned in the request. Review the resulting positions and try **Paths** before running the scene.

Keep `pos` as `[x,z]` and use a separate `elevation` field on the actor, a schedule entry, a reaction or a resident goal. Each patrol stop uses `[x,z]` for terrain or `[x,z,y]` for an absolute height in meters. Explicit zero is meaningful. A focused Animation request checks the model's ordered points against an exact English patrol with at least two resolved stops. The scripted tests exercise specialist permissions and team handoffs. Output from a particular set of weights can vary.

## Edit a production asset

Open **Project → Voiced scene · Sun Archive** and apply the example. In **Local LLM**, select Vessel and pin **Surfaces** for `Set the roughness of this surface to 0.35`. Inspect the copper finish and apply the change. In **Play**, talk to Mina and check that answering her still changes the vessel to jade marble. Back in Grove, select Mina and pin **Voices** for `Set the pitch of this voice to 1.1`. Apply the pitch change and choose **Project → Prepare voices** to update the recordings. Choose **Writing** to change the spoken words. See [production tools](PRODUCTION.md) and [voice preparation](SPEECH.md).

The seven asset and gameplay roles each return one change to their assigned field. Select a compatible record for Sculpting, Surfaces, Rigging, Acting, Voices or Tactics. For Progression, select a zone or clear the selection. The local adapter merges changed settings into the current field before validation. A new mesh profile starts from its own defaults. An imported model can be resized through the focused adapter. Choose **Project → Import GLB on selection…** to replace its geometry.

Progression preserves other profile IDs but replaces each profile returned by the model in full. Check the skill distribution and every perk in the preview. For an exact single-perk revision, use the [English build commands](BUILDS.md). A project with progression disabled retains the profiles until you enable that module.

## Direct an expression

Checkpoint 05H adds **Acting**. In full editing, open **Sun Archive** and select Mina. In **Local LLM**, choose **Acting**, ask `Make her look curious.` and preview the change to `actors.mina.expression`. After applying it, ask `Set the expression intensity to 0.35.` to soften the same expression. Assign a model separately under `agents.acting` in `grove.agents.json`. Its sole permission is `expression`.

An actor’s expression is the default. A dialogue line can override it for the current speaker, including a speaker chosen by a conditional variant. All speakers for that line must be rigged. In **AI team**, these two requests produce a single review.

```text
@acting actors.mina: Make her look curious.
@acting dialogue.welcome: Give this line a worried facial expression.
```

Mina looks worried during Welcome and curious when the line ends. The override belongs to the line across subtitle languages. Use `Clear Welcome’s expression.` in **English** to restore the actor default. In a local Acting request, a mood-only edit preserves an existing intensity. When you want both settings, specify both, as in `Set the facial expression to happy at 60 percent.`

The supported moods are neutral, happy, sad, angry, surprised, worried and curious. Intensity ranges from 0 to 1. Omitted intensity defaults to 1 on a new expression. The role cannot edit the script, voice, speaker, rig or audio cues. [Mouth timing](ALIGNMENT.md) follows the recording independently. For a walkthrough with measured checks, see [the performance trial](PERFORMANCE_TRIAL.md).

## Using a different assistant

Choose **External** to prepare a manual handoff. The clipboard prompt contains the selected specialist’s instructions. General planning can include the project theme and relevant records. Acting limits project context to the selected target ID, its table and the expression. The local Acting model receives the request and relevant expression values without the script or voice profile. Review it before sharing any project details outside your computer. Ask for the single JSON object containing `ops`, without code fences. The prompt omits embedded mesh bytes. A pasted response must supply complete replacement values for any nested fields it changes. Use the editor for imported geometry. The validator accepts world data only. Executable scripts, editor actions and specialist settings remain outside the world format.

## Verification

Run these commands at the project root. The first two check routing, role isolation, context and HTTP behavior without calling a real model or installing any Node packages. The Ollama checks use a test double.

```sh
godot --headless --path . --script tests/model_test.gd
node --test tools/bridge/bridge.test.mjs
```

With both GGUF files loaded, this optional integration check submits eight requests. Substitute the filenames printed by the bridge. The first two requests check an exact line and a rust edit. Six more edit an in-memory copy of the supplied RPG. The first model handles writing, enemy stats, scaling and patrols. The second handles materials. Each step checks the whole world for unintended changes. The final line is checked for novelty and scope only. The test never writes your game.

```sh
godot --headless --path . --script tests/model_test.gd -- --live writer.gguf artist.gguf
```

The GGUF adapter accepts up to 6,000 input tokens. Local model requests time out after three minutes. Split long requests, select the target first and prefer one type of edit per turn. Small models may invent IDs, add fields or return invalid JSON. The additional `tests/brief_test.gd` group uses the first loaded model for six more calls when you opt in with `--live`. It checks a generated three-stop route, two assigned specialists and one mixed sign edit planned by a director. The live configuration and production tests add two requests each. The production check edits Vessel’s roughness and Mina’s pitch and compares the full candidate world against the two expected changes. The [Acting test](../tests/acting_specialist_test.gd) adds four live requests to the first model. It checks two mood changes, a strength-only adjustment and a combined mood and intensity edit against complete expected worlds. Its offline checks cover role isolation, alternate speakers, external prompt contents and two explicit team assignments. These examples cannot predict reliability across arbitrary requests.

```sh
godot --headless --path . --script tests/config_test.gd -- --live writer.gguf artist.gguf
godot --headless --path . --script tests/production_test.gd -- --live writer.gguf artist.gguf
godot --headless --path . --script tests/acting_specialist_test.gd -- --live writer.gguf artist.gguf
```

## Tune a living world

Use **Local LLM → Simulation**. Select a zone or clear the selection for world settings. Select an actor or faction for individual behavior. The local adapter asks for changed fields and folds them into a single scoped edit for review. Nested streaming values are merged. Schedule and link edits replace those collections in full, so inspect existing entries in the diff. Use **English** to change one daily stop deterministically. Set the clock or enable simulation first if configuring actor behavior via a raw model edit.

On the Tidewatch example, **AI team** accepts these explicit lines.

```text
@simulation world: Make each second advance the clock by four game minutes.
@simulation actors.lio: Give this character a walking speed of 2.5 meters per second.
```

Use `world` only for explicit Simulation, Progression, Continuity, Translation, Archivist, Economy, Diplomacy, Partition or Atlas assignments. The director cannot grant itself that target. See [team examples](BRIEFS.md). The automated live test uses a fixture with Ada and the same requests. It checks the rate, walking speed, prior streaming settings, daylight switch and actor position. The broader command set is tested against the [offline grammar](LIVING.md). Open-ended models vary by prompt, weights and runtime. Grove rejects invalid plans. A valid plan still needs your review.


## Texture budgets

In full editing, choose **AI team** and send `@atlas world: Give the texture budget 1536 KiB.` The specialist can propose one [texture streaming setting](TEXTURE_STREAMING.md) at a time. Separate requests can share one review. When two proposals disagree about the same setting, specify `Keep the last proposal for textures.layers.` or change the requests. Assign a dedicated model to `agents.atlas` in `grove.agents.json` if desired.

The `atlas` role handles the budget, resolution cap, layer count, range, per-frame uploads, storage compression and monitor. Use `surfaces` to change a prop’s finish or `textures` for a simple tint or kit texture. The atlas specialist cannot modify those properties. In focused editing, switch to full editing for a project-wide change. Model requests still need review for wrong quantities or units.

## Campaign requests

Three campaign specialists translate a local request into a single Grove English command. The compiler calculates digests, merges the new data and validates the result. Use `@continuity world: Autosave every 90 seconds.` in **AI team** on Signal Atlas. The live bridge test checks that the slot names, travel trigger and rotation size stay intact. Translation and Archivist also have offline compiler and permission tests. The local model can still produce invalid commands.

For relevant queries the writer and general planner see a bounded set of facts, branch labels, sources and stale-source markers. Review the clipboard before sharing an external prompt. See [campaign tools](CAMPAIGN.md) for scope rules and explicit priority controls.
