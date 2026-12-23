# Local models (Ollama and GGUF)

For **AI setup**, connecting a ChatGPT plan, and Claude, Gemini, or Venice through the bridge, see [Connect ChatGPT or another AI provider](CP10-AI.md). This guide covers running local models on your own computer.

You can build, preview, play, and export without any model. Offline commands handle structured instructions, while a connected local model interprets free-form prose and proposes edits in Grove's JSON schema. Grove ships no model weights, tokens, or background downloads.

## Try a local edit

1. Open **Project -> Open sample (Last Relay)** and click **Apply**.
2. Click **AI setup** in the prompt bar (or open **Project -> AI setup**). Select **Ollama** or **GGUF bridge**, click **Test connection**, pick a loaded model (and an **Effort** level if shown for Ollama), and click **Use model** (or click **Use grove.agents.json defaults** to use your per-role config).
3. Switch the zone menu to **Glass Basin** and select **Drum**. Enter `@textures Set texture to rust.` and click **Preview**. The leading `@textures` sends the request to the Textures specialist. Watch the model’s progress and edits in the side pane. The status bar shows elapsed time. Click **Cancel** in the prompt bar to stop. Once finished, **Details** shows a plain-English summary of the change to `props.drum.texture` (click **Show JSON** on structured edits to inspect raw fields). Click **Revise** beside **Discard** and **Apply**, type a follow-up note, and press **Enter** to adjust the preview (if you cancel before any edits finish, you keep the last preview and your note). Click **Apply** to save the final result as one **Undo** step, or **Discard** to cancel.
4. Switch back to **Relay 09**, select **Mara Vale**, and enter `@writing Set the dialogue to "The lock remembers."` Click **Preview**. The leading `@writing` sends the request to the Writing specialist, which updates `dialogue.hello.text` while keeping her choices, rewards, and conditions intact. Shared dialogue nodes update all speakers linked to them.

A prompt without a leading role name goes to the general model, which sees the project and every kind of record and can create or edit several records at once. It may also write [game scripts](SCRIPTS.md) for any game behavior. Grove checks those and runs them as code it writes itself, which reaches nothing outside the game state, and the review shows their source before you apply. The model can continue over several replies. Each follow-up includes the current game, or part of it if the game is large, the model’s note on the work left and a list of recent changes. Grove keeps the edits that pass its checks and sends the model each problem with the rejected edit. You can see the problems as the model works and review the changes together. Correction rounds continue until the model says it is done, it asks you a question, you cancel, or [a provider error Grove cannot retry](CP10-AI.md#live-progress-review-and-revisions) stops the run. **Revise** appears for a general edit unless the model chose to continue it over several replies. Corrections do not hide it, and the next revision starts from the combined edits in the preview. Start a prompt with a role name from `grove.agents.json`, such as `@writing` or `@structures`, to use that specialist. Selecting an individual record limits focused roles (Writing, Textures, Modeling, Animation, Combat) to one patch on that record. Selecting a zone gives context for new objects. Clear your selection when a prompt creates several linked records. To switch back to offline commands, open **AI setup** and click **No AI (offline)**.

## Option A: Ollama

Start your local Ollama service on loopback port `11434` (`http://127.0.0.1:11434`) with at least one local chat or instruction model installed (`ollama list`). Grove reads `/api/tags` and sends streaming requests to `/api/chat`. It skips remote entries and cloud-tagged models. Ollama thinking models (such as Qwen3 or DeepSeek-R1) stream reasoning into the **Thinking** section of Studio's live view; non-thinking models omit that section. Models whose `/api/show` metadata includes `"vision"` in `capabilities` also receive preview pictures when **Send preview pictures to the model** is enabled in **AI setup**; text-only models note that once and carry on as usual.

In **AI setup -> Ollama**, click **Test connection**, pick a model, and click **Use model** to use that tag for the current session. For models whose `/api/show` metadata reports named thinking levels (such as `low`, `medium`, and `high` on gpt-oss models), **AI setup** shows an **Effort** menu beside the model at its default and sends that level in `think` for the session. Models with boolean on/off thinking and older Ollama versions without `thinking` metadata in `/api/show` hide the menu. If you choose **Use grove.agents.json defaults**, each role uses its `model` entry in `grove.agents.json`, or the first eligible installed Ollama tag if `model` is blank (with no session effort override). Pick a chat or instruction model that outputs valid JSON; embedding models cannot propose scene edits. Focused editor supports local models as well as hosted providers, including live streaming, preview pictures for vision-capable Ollama models, concurrent jobs, and **Revise**. Local models also support live streaming and **Revise** in **Component lab**.

**AI setup** sets how many [model jobs run at once](CP10-AI.md#several-model-jobs-at-once). Ollama accepts concurrent requests, so your Ollama server queues or batches them according to its own parallel setting.

## Option B: GGUF bridge

The optional Node.js bridge requires Node.js 22.13 or newer, a compatible native build of `node-llama-cpp`, and your own GGUF instruction weights. `npm install` installs `node-llama-cpp` alongside the official Claude and Gemini SDKs (`@anthropic-ai/sdk` and `@google/genai`). Run these commands from the project root and leave the bridge running while editing:

```sh
cd tools/bridge
npm install
node bridge.mjs --gguf /models/writer.gguf --gguf /models/artist.gguf
```

Substitute your actual `.gguf` paths. Without `--gguf`, `node bridge.mjs` serves only the [Claude, Gemini, and Venice routes](CP10-AI.md#use-claude-gemini-or-venice). Each file needs a unique basename. Loaded models stay in memory, and each request gets a fresh context. Stop any other service using port `4389` first. The bridge listens on `127.0.0.1:4389`, streams JSON deltas into Studio's **Steps** and **Edits** live view (GGUF models omit **Thinking**), accepts loaded filenames only, and serves no Godot project data.

In **AI setup -> GGUF bridge**, click **Test connection**, pick a loaded `.gguf` file, and click **Use model** for the current session, or click **Use grove.agents.json defaults** for per-role GGUF assignments. The GGUF bridge has no effort control (so **AI setup** hides the **Effort** menu) and `node-llama-cpp` does not accept images (so Grove notes that once and carries on text-only).

The local GGUF bridge runs one generation at a time. Grove queues extra GGUF jobs cleanly behind the active one instead of failing them, whatever **Model jobs at once** is set to.

## Configure specialist roles

Choose **Project -> Specialist config** or edit `grove.agents.json` at the project root. The version 2 file defines 31 game-authoring roles plus the [focused-editor role](FOCUS_LANGUAGE.md) (`focus`). The `focus` role proposes search, cache, or view changes inside Focused editor and cannot alter game records.

Each role object contains four fields:

- `provider`: `"ollama"` or `"gguf"`
- `model`: an installed Ollama tag (or `""` for the first eligible tag) or a loaded `.gguf` filename
- `system`: the role's instruction prompt (keep credentials and private information out)
- `permissions`: a nonempty subset of that role's maximum grants

This example replaces `agents.writing` with a local GGUF model:

```json
{
  "provider": "gguf",
  "model": "writer.gguf",
  "system": "Write spare lines for a desert radio drama. Let concrete details carry the threat. Preserve quoted lines.",
  "permissions": ["text"]
}
```

Set `agents.textures` to `"provider": "gguf"` and `"model": "artist.gguf"` while keeping its system prompt and `"surface"` permission. Click **Use grove.agents.json defaults** in **AI setup** to activate per-role routing; Grove rereads `grove.agents.json` on each request.

| Specialist | Maximum editing scope |
| --- | --- |
| Writing | Dialogue and prop text, or descriptions of zones, items, and quests |
| Textures | Basic prop texture and tint, actor or enemy tint |
| Modeling | Prop kind, name, scale, rotation, basic texture, and tint |
| Level | Zones and props, actor position and elevation, enemy position |
| Gameplay | Actors, props, items, factions, dialogue, quests, and goals |
| Animation | Actor patrol waypoints, including elevation |
| Lighting | Theme and zone style |
| Quests | Goal, quest, dialogue, item, and faction records, dialogue links, and prop conditions |
| Combat | Enemy and item records |
| Simulation | Project simulation settings, one actor's speed/schedule/reaction, or one faction's links and hourly drift |
| Sculpting | One prop's `mesh` recipe or imported model dimensions |
| Surfaces | One prop's `finish` recipe, material maps, and UV settings |
| Rigging | One actor's `rig`, proportions, gait, and gestures |
| Acting | The `expression` field of one rigged actor or dialogue line (mood and intensity) |
| Voices | One actor's `voice` profile, pitch, speed, and volume |
| Progression | Project `builds` (skill budgets, XP thresholds, perks) |
| Tactics | One enemy's `tactics` or one weapon item's `weapon` settings |
| Continuity | Project `saves` policy only (cannot read or edit player save files) |
| Translation | Project `localization` or the selected dialogue record's translations and variants |
| Archivist | Project `lore` with local source digests |
| Terrain | Selected zone's terrain elevation features, paint, and slope |
| Architecture | Selected walkable building's construction settings |
| Structures | Prop records (including rooms, stairs, ramps, bridges, decks) and player spawn zone, position, and elevation |
| Detail | Selected procedural prop's mesh detail distances |
| Economy | Project trade and crafting settings in `exchange` |
| Diplomacy | Project faction relations and effects in `diplomacy` |
| Residents | One actor's `mind` settings for memory and reactions |
| Deadlines | One goal's `timer` |
| Partition | Project world-page settings in `partition` |
| Atlas | Project texture streaming settings in `textures` |
| General | All ten record tables, including [game scripts](SCRIPTS.md), and project settings, within role permissions |
| Focus | Editor search, view, and preview controls in [Focused editor](FOCUSED_EDITING.md) |

See [Data, usage, and access](CP10-AI.md#data-usage-and-access) for which records a general game build or edit sends. The project settings include any the model invented and leave out the file version, storage format and save migrations. Imported mesh data, scene paths and embedded surface images stay out of the record descriptions. A request can carry about 200,000 characters of game records, plus up to 200,000 characters of records the model looks up, so pick a context size with room for the games you build. The model sees the built-in shapes, textures, finishes, moods and character styles as examples and can design other shapes from parts. Specialists still receive context tailored to their task and can look up other records. A valid edit can still break a quest design, so review the diff and check routes with **Project -> Tools -> Check routes** before saving.

## Scoped edits by subsystem

- **Rooms and walkable structures**: select a box, room, or structure, start the prompt with `@structures`, and describe rooms, multistory buildings, stairs, ramps, bridges, or decks. The `structures` specialist edits props and player landings. Without `@structures`, the general model handles the prompt. See [Place and edit objects](ROOMS.md) and [structure commands](LEVEL_ENGLISH.md).
- **Actor routes and multilevel travel**: select an actor and start the prompt with `@level` to edit its elevation, `@animation` for patrol waypoints (`[x, z]` on terrain or `[x, z, y]` for absolute height in meters), `@simulation` for speed, schedule, or reaction, or `@residents` for resident goals. Grove shares up to 24 nearby walkable floor centers as context. Inspect results in **Project -> Tools -> Actor routes** before playing. Enable simulation offline (`Enable simulation.`) first if the project has no simulation block.
- **Materials, meshes, rigs, and voices**: select a prop and start the prompt with `@surfaces` (`finish`) or `@sculpting` (`mesh`), or select an actor and start it with `@rigging` (`rig`), `@voices` (`voice`), or `@acting` (`expression`). After changing voice settings, run **Project -> Prepare voices** to regenerate audio clips. Use **Project -> Import GLB on selection...** to replace geometry with a static `.glb` file. See [production tools](PRODUCTION.md) and [voice preparation](SPEECH.md).
- **Facial expressions**: select a rigged actor or a dialogue line whose speakers are rigged, and start the prompt with `@acting`. Ask for moods `neutral`, `happy`, `sad`, `angry`, `surprised`, `worried`, or `curious` with intensity from `0` to `1` (defaults to `1` on a new expression; mood-only edits preserve existing intensity). The `acting` role edits only `expression` and leaves dialogue text, voice, and rig unchanged.
- **Simulation, texture streaming, and campaign settings**: select a zone or clear your selection, then start the prompt with `@simulation` for project-wide simulation (`clock`, `daylight`, `streaming`), `@atlas` for texture streaming, `@continuity` for save policy, `@translation` for localization, or `@archivist` for lore. Schedule and faction-link edits replace those collections in full, so inspect existing entries in the diff. For exact one-line edits to schedules, builds, or save slots, switch to **No AI (offline)** in **AI setup** and use [offline commands](PHRASES.md).

## Limits and verification

Grove sets no time, request-size, or reply-length limit on Ollama or GGUF requests. The local model server or GGUF context size decides what fits, and Grove passes its error on when a request exceeds the model's context. If a reply contains an unfamiliar field or a reference to a missing record, Grove keeps it in the preview. See [how Grove corrects and retries replies](CP10-AI.md#live-progress-review-and-revisions).

Run these offline checks from the project root (no real weights or Node packages required for the Godot scripts; Ollama checks use a test double):

```sh
godot --headless --path . --script tests/model_test.gd
godot --headless --path . --script tests/model_stream_test.gd
godot --headless --path . --script tests/live_stream_test.gd
godot --headless --path . --script tests/model_revision_test.gd
godot --headless --path . --script tests/model_jobs_test.gd
node --test tools/bridge/bridge.test.mjs
```

After running `npm install` in `tools/bridge`, `npm test` runs both `bridge.test.mjs` and `providers.test.mjs` against local mock servers.

With two GGUF models loaded in the local bridge, these optional live checks test real inference against in-memory copies (substituting your loaded `.gguf` filenames; your saved game stays untouched):

```sh
godot --headless --path . --script tests/model_test.gd -- --live writer.gguf artist.gguf
godot --headless --path . --script tests/config_test.gd -- --live writer.gguf artist.gguf
godot --headless --path . --script tests/production_test.gd -- --live writer.gguf artist.gguf
godot --headless --path . --script tests/acting_specialist_test.gd -- --live writer.gguf artist.gguf
```

`tests/brief_test.gd` accepts the same `--live` pair for six extra calls. Results from live weights vary by model, prompt, and hardware.
