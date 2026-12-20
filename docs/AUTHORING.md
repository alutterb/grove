# Authoring and extension guide

## Run from a coding assistant

Use Godot 4.8 from the project root. The commands targeting named records below assume **Project → Open Last Relay sample → Apply**. For a blank starting world, see [brief commands](BRIEFS.md). The CLI reads `world/game.json` and prints JSON to standard output. It exits with code 1 on rejected edits. Preview first. `--apply` requires a hash bound to both the starting revision and the exact output. It will fail after any intervening edit, including a different model completion.

```sh
godot --headless --no-header --script tools/direct.gd
godot --headless --no-header --script tools/direct.gd -- --search "fuse"
godot --headless --no-header --script tools/direct.gd -- --select dialogue.hello
godot --headless --no-header --script tools/direct.gd -- --select props.rations --text "Give it a rusty metal texture"
godot --headless --no-header --script tools/direct.gd -- --select props.rations --text "Give it a rusty metal texture" --apply HASH_FROM_PREVIEW
```

Use `--input /path/to/instructions.txt` for a batch. A full replay of `examples/last_relay.txt` starts in a new empty sky. Use `godot --headless --script tools/rebuild.gd` for the read-only byte-for-byte comparison against the example in the kit. The optional `-- --refresh-sample` rewrites the example JSON and never edits your game.

To prepare a role-specific brief, start the prompt with the role name, as in `--select actors.mara --prompt "@writing Write a short greeting."`. Without a leading `@name`, the brief is for the general model. Use `--text "Write a short greeting." --local writer.gguf` to ask a loaded model. To apply a model result without rerunning inference, store only the returned `plan` field in a JSON file and run with `--select actors.mara --role writing --ops /path/to/plan.json`. Inspect the diff and quest report. Add `--apply` and that preview’s hash to commit the same data. A command-line write is external to the open editor. Reload from disk before editing there.

## Change storage from English

These two commands contain the same brief. Run the first, review its proposal and use the returned `preview` value for `HASH_FROM_PREVIEW` in the second. This works for the blank sky and an existing design.

```sh
godot --headless --no-header --script tools/direct.gd -- --mode brief --text "Enable world partitioning. Cache 5 world pages. Show partition stats."
godot --headless --no-header --script tools/direct.gd -- --mode brief --text "Enable world partitioning. Cache 5 world pages. Show partition stats." --apply HASH_FROM_PREVIEW
```

The same root file now describes a collection of pages. Preserve `world/game.json.parts/` alongside it. Model streaming controls active geometry independently. See [the storage guide](WORLD_PARTITIONING.md) for all settings and [the test commands](PARTITION_TOOLS.md) for audits, replay and profiling.

## Preview a production brief and export a game

On a blank project, try either [Sun Archive](../examples/sun_archive.brief.txt) or [Relay Arena](../examples/relay_arena.brief.txt). The following commands use Sun Archive. Inspect the `changes`, `design` and `quest_check` fields before substituting the returned `preview` value for the hash placeholder.

```sh
godot --headless --no-header --script tools/direct.gd -- --mode brief --input examples/sun_archive.brief.txt
godot --headless --no-header --script tools/direct.gd -- --mode brief --input examples/sun_archive.brief.txt --apply HASH_FROM_PREVIEW
godot --headless --no-header --script tools/direct.gd -- --select props.vessel --text "Twist it by 72 degrees"
```

The last line only previews an edit. To include that change in the exported game, repeat the last command with `--apply` and its own hash. Export reads the applied world from disk. Pass a new absolute output path.

```sh
godot --headless --script tools/pack.gd -- /tmp/Sun-Archive.pck
godot --main-pack /tmp/Sun-Archive.pck
```

A pack includes the runtime, world data and recordings used by the dialogue. It omits the author’s fact database, model configuration, editor tools and the theme’s private writing notes and voice direction. Text generated from facts and all shipped translations remain in the game. An actor’s voice profile remains part of the world. New recordings require local FFmpeg with Flite at preparation time. Existing clips play without it. See [production tools](PRODUCTION.md) and [voice delivery](SPEECH.md).

## Object identity and edits

The world version is 1. IDs are stable within each collection. Use lowercase letters, digits and underscores with a leading letter, up to 48 characters. Renaming a display name keeps all its links. Structured references are checked after the whole batch. The eight original tables hold zones, actors, props, enemies, dialogue, quests, items and factions. An optional ninth table, `goals`, defines named sequences of typed events and completion effects. An optional tenth table, `scripts`, holds [game scripts](SCRIPTS.md): each record has a `name` and its `source` text.

```json
{
  "ops": [
    {"op":"patch","table":"props","id":"rations","value":{"texture":"metal"}},
    {"op":"patch","table":"dialogue","id":"hello","value":{"text":"Does the pump still sing at night?"}}
  ]
}
```

- `put` creates a full record with an unused ID. `patch` replaces top-level fields on a record. Arrays, objects and choice lists in a patch replace the full previous value of that field. Keep the entries you want to preserve.
- `remove` deletes an existing ID. Remove or repair its incoming links in the same request.
- `project` accepts title, start, spawn, theme, modules, simulation, builds, saves, localization, exchange, diplomacy, partition, lore or memory. See [project decisions and review](CONTINUITY.md) for the English commands and read-only queries. Each supplied object replaces its entire prior value. Use JSON `null` to clear simulation, builds, saves, localization, exchange, diplomacy, partition or lore. A dialogue patch can clear `translations` and `variants` the same way. Only an approved migration can append save compatibility via the authoring workflow.
- In a record patch, `null` removes individual optional fields. Supported fields are `terrain` and `triangle_limit` on zones, `speed`, `schedule`, `reaction`, `mind`, `rig` and `voice` on actors, `mesh`, `lod` and `finish` on props, `timer` on goals, `links` and `drift` on factions, `tactics` on enemies and `weapon` on items. Clearing a custom mesh restores the underlying prop kind.
- A batch can contain 2,048 offline operations or 256 specialist operations. The editor checks all resulting records. Script paths and commands have no place in the data format. The only code is [game scripts](SCRIPTS.md), which run only in Grove's own interpreter. The schema and examples are in `addons/grove/graph.gd` and `examples/last_relay.json`.

For [custom meshes](FORGE.md), use the editor to attach a local static GLB and review its credits. Imported mesh data counts toward the 16 MiB flat file limit or the [partitioned revision budget](PARTITION_STORE.md). To show [art made in Godot](FORGE.md#show-a-godot-scene-on-a-prop), attach a visual-only `.tscn`. The game ships a checked copy pinned by its SHA-256. To resize an imported model or Godot scene, use the English resize command. A raw JSON patch of `mesh` must retain the complete embedded record. Review [save compatibility](MIGRATION.md) before committing build or ammunition changes. A compatible perk edit preserves saved point allocations. Start a fresh run if you add or remove the build system, lower the skill budget, remove a profile, or change ranged weapon IDs or ammunition capacities.

## What to extend

| Component | File | Responsibility |
| --- | --- | --- |
| Editor | `addons/grove/plugin.gd`, `studio.gd`, `stage.gd` | Main editor tab, form state, camera and model picking |
| Editing | `workspace.gd`, `english.gd`, `model.gd`, `brief.gd`, `trail.gd` | Immutable previews, revision check, parser, specialist execution |
| Knowledge | `graph.gd`, `explorer.gd` | Validation, reverse edges, text search, exact runtime choices and bounded reachability |
| Interoperability | `legacy.gd`, `import_mesh.gd`, `bake.gd`, `pack.gd` | Import browser worlds and static meshes, prepare audio, build game packs |
| Production editing | `addons/grove/production.gd` and the six `*_english.gd` parsers | Focused model edits and offline commands for optional features |
| [World rules](WORLD_RULES.md) | `runtime/deadlines.gd`, `residents.gd`, `exchange.gd`, `diplomacy.gd` | Optional clocks, witness memory, deals and group relations |
| Assets | `runtime/forge.gd`, `finish.gd`, `finish.gdshader`, `rig.gd`, `retarget.gd`, `speech.gd` | Generate meshes, materials and skeletal animation, play dialogue |
| Builds and encounters | `runtime/builds.gd`, `tactics.gd`, `tools/balance.gd` | Apply starting allocations and perks, run encounters, compare outcomes |
| Simulation | `runtime/state.gd`, `game.gd`, `goals.gd`, `modules.gd`, `migration.gd` | Quest and save logic, movement, active zone, combat |
| Movement | `runtime/settings.gd`, `simulation.gd`, `navigation.gd` | Clock, routines, bounded pathfinding and cross-zone travel |
| Streaming | `runtime/stream.gd` | Spatial index, worker preparation, frame budgets and eviction |
| Presentation | `runtime/art.gd`, `hud.gd`, `effects.gd` | Mesh kit, procedural materials, HUD, sound and weapon feedback |

The editor and player instantiate the same art definitions. Preview replays logic in an isolated simulator without starting the 3D game. Godot creates the actual nodes from the world file at run time. Changes made to individual runtime nodes with the standard Godot inspector do not round-trip back to the world. Put new mechanics into the schema, simulator and both editing paths. Add regression tests before advancing the capability ledger.

## Verification and checkpoints

```sh
python3 tools/verify.py --scale --report /tmp/grove-checks.json
python3 tools/progress.py
```

Python 3 and Godot 4.8 run the core offline checks. Node.js enables the bridge tests. FFmpeg with the Flite filter enables the live synthesis portion of the speech checks. To repeat the full local-model run, start the GGUF bridge per [MODELS.md](MODELS.md) and pass `--live writer.gguf artist.gguf` to the verifier. Use the names the bridge prints. The captured run used Qwen 1.5B and 0.5B local GGUF files on CPU. A compatible but different model can produce different answers. The report includes model replies, so review it before publishing your own.

`docs/checkpoints.json` is the tracked source for all 16 systems. Each specific achievement has a checkpoint and date. Each full system needs a separate passing acceptance test, an entry in `closure_evidence`, no remaining items and an ISO date in `closed_on` before it can be marked Closed. The proposed next checkpoints have no scheduled date. To update the tracker, edit the ledger, run `python3 tools/verify.py --scale --live writer.gguf artist.gguf --report docs/checks.json` using your local model names and run `python3 tools/progress.py`. This release requires the live report for results claiming live inference. Normal offline verification needs no models. Maintain the baseline counts and archive each prior ledger and report when advancing a checkpoint. The Godot view reads the ledger directly. The Markdown and HTML reports are snapshots.

[Fitted gestures and geometry limits](MOTION.md) are optional. `Graph.errors` checks the field types and references. Use `Store.verify` on an expanded design to enforce the actual triangle budget. When publishing focused edits, `page_writer.gd` validates complete records as it visits each page.

The suite covers eleven English briefs, the original RPG, a live local director, simulation and asset specialists, time and movement previews, actor scheduling, synthetic cell workloads, spoken dialogue and tactical encounters. It does not establish finished narrative quality, production performance, model reliability across all prompts or general solvability of new 3D spaces. The bounded quest search avoids irrelevant actions and assumes valid movement and winnable battles. Keyboard playtests use known sample layouts and isolated saves. For reproducible combat comparisons, see the [encounter tests](TACTICS.md).

## Reusable prop behavior

The optional `components` dictionary stores shared definitions and `bindings` associates prop IDs with a component and parameter overrides. Use the [component guide](COMPONENTS.md) to design, test and export these through the editor. Existing projects can omit both dictionaries.
