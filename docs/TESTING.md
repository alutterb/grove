# Grove verification and tests

Run these commands from the directory containing `project.godot` with Python 3 and desktop Godot 4.8 on your `PATH` (pass `--engine /path/to/godot` or set `GODOT` if needed). Node.js runs the optional local GGUF bridge tests. The default suite needs no model weights or accounts and runs offline.

```sh
python3 tools/verify.py --only studio_test
python3 tools/verify.py --only "play game pack"
python3 tools/verify.py --scale --report checks-local.json
```

After a major release, run the full suite with `python3 tools/verify_parallel.py --jobs 6 --report <file>`, replacing `<file>` with the report path.

Pass one group name to `--only` (quote names with spaces, such as `"play game pack"` or `"encounter endurance"`). Each group runs in a temporary project copy with its own home directory and sample world, isolating your current `world/game.json`, installed models, Godot cache, saves, and `node_modules`.

`tools/verify.py` discovers `tests/*_test.gd` from the repository. Each test prints a summary containing `checks` and exits zero on success; Godot script errors fail the group even with exit status 0. `--scale` adds large graph, region, and extended encounter trials. It also holds a mock ChatGPT stream silent for 152 seconds in `hosted_build_test`. Run `python3 tools/verify.py --only hosted_build_test` for the shorter offline test of both prompt paths, cancellation, replies over 4 MiB and replies ChatGPT ends early. `--live writer.gguf artist.gguf` enables live calls against your running [local GGUF bridge](MODELS.md) for model, config, brief, production, campaign, rules, world building, partition, focused editing, rigging, acting, planning, and atlas specialist groups. The default run uses simulated providers; live weights, timings, and GPU results vary by host.

## Core UI, streaming, and AI tests

- `studio_test`: full editor workflow, selection, diff review, undo/redo, configured-provider routing (Ollama, ChatGPT, Claude, and Gemini mocks), and offline fallback guidance.
- `welcome_test`: built-in Welcome guide walkthrough, preview comparison, save, and playable goal.
- `room_studio_test`, `stage_gizmo_test`, `change_review_test`, and `scene_placement_test`: box placement outside occupied footprints, room overlap warnings, plain-English review summaries and **Show JSON**, Shift-drag, resize handles, cube-to-room conversion, room-group rotation, and per-item editing.
- `creator_setup_test` and `plan_connection_test`: all six **AI setup** tabs (ChatGPT, Claude, Gemini, Venice, Ollama, GGUF bridge), per-model **Effort** pickers, ChatGPT OAuth loopback callback, token validation, error handling, and bug report panel.
- `model_feedback_test` uses queued replies for all authoring roles, Team, Trail, Plan and component revisions. It checks the rejected edit and diagnostic in the next request, valid edits on either side of a rejection, sandbox checks, design locks and the final replay. It also checks how a run ends: an empty edit list, missing behavior, a question, or a problem only the person can fix, such as a locked design. It checks that extra reply fields leave the edits in place and that a corrected director list runs each waiting task once. It simulates a page writer rejection at the workspace boundary because the current writer always returns success. Run `python3 tools/verify.py --only model_feedback_test`.
- `feedback_backoff_test` and `feedback_gaps_table_test`: growing retry waits and **Cancel** on a fake clock, temporary and final provider errors, question detection, edits kept from interrupted replies, and local request limits.
- `model_test`, `model_stream_test`, `live_stream_test`, `model_revision_test`, `model_jobs_test`, `model_eyes_test`, `big_room_test`, `game_prompt_test`, `game_scripts_test`, `script_build_test`, `script_containment_test`, `script_objects_test`, `script_objects_scene_test`, and `bridge`: general-model prompts and `@name` specialist calls, permissions, HTTP transport, NDJSON/SSE streaming and effort fields across Ollama, GGUF bridge, ChatGPT, Claude, and Gemini, readable live view (**Thinking**, **Steps**, **Edits**, **Pictures**), proposal **Revise** loops, preview pictures sent back to the model, record lookup in large games, saved drafts, focused edits to characters and enemies, model-written game scripts, the code Grove writes for them, what they do to objects, characters and enemies, and their containment, plus Node bridge unit tests (`node --test tools/bridge/bridge.test.mjs`, including Venice against a local mock server; run `npm test` in `tools/bridge` after `npm install` to include `providers.test.mjs` against mocked Claude and Gemini SDK servers).
- `free_live_stream_test`, `free_make_test`, `free_make_loop_test`, `free_make_resilience_test`, `free_make_workflow_test`, `free_make_finish_check_test`, `free_watch_test`, `live_view_test`, and the `clean_map*_test` groups: [free-made games](CP10-AI.md#free-made-games) with scripted model replies. `free_live_stream_test` checks the **← Games** button, blank projects, recent games and drafts, live streaming across all five provider wire formats, step folding, scroll lock, quiet waits, bounded tails, compaction, and literal BBCode. The independent clean map groups cover the core map, areas, board, fresh projects, names, objects, scenery, turns and view. The other groups cover sandbox isolation and network limits, the tool loop, the import and start check on finish, long builds, provider switching, refusals, **Stop**, item tracking, item names, levels, **Apply**, **Undo**, **Play**, **Watch**, opening screens and moving around the 3D view. All of these groups run real sandboxes, so they need `bwrap`, `mutter`, `dbus-run-session` and a GPU render node at `/dev/dri/renderD128`; `free_make_test` also needs `pasta` and `nft`. A group with something missing prints what is missing and is skipped; `free_live_stream_test`, `free_watch_test` and `live_view_test` still run their checks that need no sandbox. Set `GROVE_TEST_ONLINE=1` to also check live DNS and HTTPS to `pypi.org` from inside the sandbox; otherwise `free_make_test` prints `skipped` for those checks. `wayland_filter_test` checks the **Play** window's Wayland filter against a fake compositor and needs only Linux and `/usr/bin/python3`. `host_command_test` checks that folder names and overlay ids containing shell commands never run them during **Apply**, discard and cleanup; it has the same needs. `sandbox_symlink_test` checks that a symbolic link at or below the project folder stops a build or command before anything outside is changed, and that a project under a linked parent folder still works; it needs only Linux, and also runs real sandbox commands when `bwrap` works. `build_speed_test` checks the hints about fast tests, JPEG pictures for the model, the shader cache kept per game, and the Godot editor kept open for imports during a build; it needs what the free-made game groups need. `editor_speed_lowhang_test` checks that the faster item matching, folder lookup, game check and 3D view lists give the same answers as before, and that quitting removes the item list's copy of the game; it needs no sandbox, display or GPU. `editor_speed_bg_imports_test` checks that finished imports, item lists and tool checks are reused by builds, **Apply**, **Undo**, **Redo** and **Send**, that importing leaves the game folder untouched, and that background file work cannot replace newer results; without a sandbox and display it still runs its checks that need neither. `editor_speed_final_test` checks that the running 3D view loads changed scripts and scenes without a new process and starts a new one for any other change, that folded item list rows are made when they are opened or selected, and that shadows are off only while the camera moves; without a sandbox and display it still runs its checks that need neither.
- `english_test`, `phrases_test`, and `first_games_test`: offline command syntax, `docs/PHRASES.md` runnable examples, optional modules, and the three starter games.
- `recovery_test`, `recovery_studio_test`, and `standalone_test`: backup rotation, interrupted-write recovery, CP09 import, standalone export, and template checksum checks.

## Saved game checks and continuous integration

The [Grove PR tests workflow](../.github/workflows/pr-tests.yml) runs the Node bridge tests, core headless Godot 4.8 groups and every new or modified `tests/*_test.gd` group on Ubuntu for pull requests to `main`. The runner has no GPU render node, so streaming, Watch, Live View, `editor_speed_bg_imports_test` and `editor_speed_final_test` run only their checks outside the sandbox. The `clean_map*_test`, `free_make*_test` and `build_speed_test` groups are not core groups; if a pull request changes one, it is skipped but still listed as `PASS`, so run it locally. [Grove verification](../.github/workflows/verify.yml) runs the full suite manually or on pushes to `main` when enabled.

See [Check the game after an edit](CI.md) for running saved checks and [the private Git worker](GIT_CI.md) for local push triggers. `tools/ci.py` runs your saved game checks before the engine suite (`--game-only` skips the engine suite).

- `game_checks_test` tests parsing, prop and goal assertions, timeouts, quests, and partitioned worlds.
- `checks_studio_test` tests the Studio checks board (goal picker, jumping to failing lines, saving, reopening, cancellation, and concurrent edits).
- The [rendered capture](measurements/05J-checks-ui.json) records an original failure and corrected trip; [independent checks](CI_REVIEW.md) cover altered reports and missing pages.

Run these probes from the project root (`workflow_trial.py` needs PyYAML; `--capture` needs a desktop GL display):

```sh
python3 docs/measurements/git_ci_trial.py --report ../my-git-check.json
python3 docs/measurements/full_ci.py --report ../my-full-job.json
python3 docs/measurements/ci_review.py --report ../my-review.json
python3 docs/measurements/engine_replay.py
python3 docs/measurements/workflow_trial.py
godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 1280x800 --fixed-fps 20 --write-movie /tmp/checks.avi --script tests/checks_studio_test.gd -- --capture
```

## Reproduce a failure

`tools/verify.py` stops at the first failing group. With `--report`, it writes completed results, failing output, commands, exit codes, timeouts, SHA-256 source and fixture fingerprints, runtime versions, and flags (`<run>` masks temp paths).

```sh
python3 tools/verify.py --replay checks-local.json --report reproduced.json
python3 tools/verify.py --replay checks-local.json --only graph_test
python3 tools/verify.py --only graph_test --scale --report after-fix.json
```

Replay rebuilds commands from the group name and scale flag and ignores shell strings inside the report. Changed source hashes or engine versions halt replay (`bridge` also checks the Node version). Repeat `--live` arguments when replaying live model tests. Run `python3 tools/verify.py --only replay` to verify failure reproduction and changed-source rejection.

## Subsystem test groups

### Materials and texture streaming

See [texture streaming](TEXTURE_STREAMING.md) and [the Echo Kiln trial](SURFACE_TRIAL.md).

| Group | Coverage |
| --- | --- |
| `texture_tile_test` | Recipe identity, storage, pixels, seams, normal reconstruction, corruption checks |
| `texture_jobs_test` | Worker limits, stale data, regeneration, shutdown |
| `texture_atlas_test` | Shared banks, isolated layers, material restoration |
| `texture_stream_test` | Distance sorting, mixed tile sizes, compaction, turnarounds, per-frame upload limits |
| `texture_english_test` | Offline commands, validation, review, persistence, undo |
| `atlas_specialist_test` | Permissions, context, conflicts, replay, and seven live calls with `--live` |
| `texture_bake_test` | Distinct packed tiles, raw and Zstd storage, opt-out, variants |
| `texture_studio_test` | Menu, editable budget, inspection, undo, redo, play, event-driven finish swaps |
| `surface_trial_test` | Full route, pressure, material readback, portals, save restoration |

Desktop GL checks (requires a display; recorded in [05J-texture-gl.json](measurements/05J-texture-gl.json) and [05J-texture-ui.json](measurements/05J-texture-ui.json)):

```sh
for scene in texture_atlas texture_stream surface_trial; do
    godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 480x300 --fixed-fps 60 --script tests/${scene}_test.gd
done
godot --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 20 --write-movie glaze.avi --script tests/texture_studio_test.gd -- --capture
```

`godot --headless --fixed-fps 60 --script docs/measurements/texture_scale.gd` runs the 6,144-gauge pack scale check ([05J-texture-scale.json](measurements/05J-texture-scale.json)) using [texture_tour.gd](measurements/texture_tour.gd). No test here measures GPU VRAM.

### Modeling, motion, and performance

See [motion](MOTION.md), [Soundhouse walkthrough](MODELING_TRIAL.md), [performance trial](PERFORMANCE_TRIAL.md), and [speech alignment](ALIGNMENT.md).

| Group | Coverage |
| --- | --- |
| `fitting_test` | 144 body builds, bounds, clothing, item mounts, ankle drift |
| `retarget_test` | Four gestures across 72 source, target, and hand combinations |
| `fitting_english_test` | Offline fitting edits, reset, retarget, delete source, undo |
| `rig_specialist_test` | Role scope and four optional live edits (`--live`) |
| `geometry_test`, `geometry_budget_test` | Triangle accounting, 20,000 placements, exact limits, undo, export |
| `lineup_test`, `modeling_trial_test` | Studio lineup controls, Soundhouse revisions, keyboard traversal, colliders, interactions |
| `face_rig_test`, `performance_trial_test` | Morphs across six fittings, locomotion, attachments, audio |
| `phonemes_test`, `expression_english_test`, `acting_specialist_test`, `performance_studio_test` | Timing, cache, expression commands, acting role isolation, Studio preview |

Desktop GL and timing checks:

```sh
godot --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 20 --write-movie first-light.avi --script tests/lineup_test.gd -- --capture
godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 480x300 --fixed-fps 60 --script tests/face_rig_test.gd
godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 480x300 --fixed-fps 60 --script tests/performance_trial_test.gd
godot --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 24 --write-movie performance.avi --script tests/performance_studio_test.gd -- --capture
python3 docs/measurements/voice_timing.py --check docs/measurements/05H-voice-timing.json
python3 docs/measurements/shipped_timing.py --check docs/measurements/05H-shipped-timing.json
```

`godot --headless --fixed-fps 60 --script docs/measurements/cast_scale.gd` runs the 61-performer / 280-prop geometry budget trial ([05J-cast-scale.json](measurements/05J-cast-scale.json)).

### Focused editing and world partitioning

See [Focused editor](FOCUSED_EDITING.md) and [World partitioning](WORLD_PARTITIONING.md).

| Group | Coverage |
| --- | --- |
| `page_lens_test` | Indexed search, spatial queries, cache eviction, malformed records |
| `focus_english_test`, `focus_plan_test` | View commands, single-object edits, optional live local requests |
| `page_writer_test`, `focus_store_test`, `focus_desk_test` | Streaming validation, atomic copies, 24-step undo, Focused editor UI |
| `partition_language_test`, `partition_store_test`, `page_cache_test` | Partition settings, immutable pages, read-ahead, eviction, error handling |
| `partition_play_test`, `partition_studio_test`, `partition_scale_test`, `partition_tools_test` | Runtime page loading, Studio map, 96-portal export ([PARTITION_SCALE.md](PARTITION_SCALE.md)), and trace replay ([05D-pages.json](measurements/05D-pages.json)) |

Additional probes:

- `python3 tools/focus_benchmark.py --check docs/measurements/05K-memory.json` (or `--report new-memory.json` on Linux).
- `godot --headless --fixed-fps 60 --script docs/measurements/focus_examples.gd` (cross-genre single-object check, [05J-focus-examples.json](measurements/05J-focus-examples.json)).
- `godot --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 20 --script docs/measurements/focus_walk.gd -- --capture` (rendered Weather Archive walkthrough, [05J-focus-ui.json](measurements/05J-focus-ui.json)).
- `python3 tools/partition_compatibility.py --report new-compatibility.json` (repartitions and runs all 14 small examples, [05J-compatibility.json](measurements/05J-compatibility.json)).

### Campaign, production, terrain, and living regions

| Group | Coverage |
| --- | --- |
| `campaign_test`, `campaign_ui_test`, `saves_test`, `locale_test`, `lore_test`, `audit_test`, `fuzz_test` | Save slots, 30-day autosave/migration cycles, localization, lore facts, audits, fuzzing (full speech audio needs FFmpeg with Flite) |
| `garden_test`, `deadlines_test`, `residents_test`, `exchange_test`, `diplomacy_test`, `ik_test`, `semantic_test`, `specialists_test` | Deadlines, witness memory, trade/crafting, faction pacts, IK contact, semantic search, four constrained translators |
| `walkthrough_test`, `endurance_test`, `profile_test` | Autonomous obstacle traversal, save endurance, trace gate evaluation ([PROFILE.md](PROFILE.md)) |
| `planner_test`, `plan_model_test`, `plan_play_test` | Multi-step planning engine, repair, and collision pathing ([PLANNING.md](PLANNING.md)) |
| `samples`, `forge_test`, `finish_test`, `rig_test`, `speech_test`, `archive_walk_test`, `builds_test`, `tactics_test`, `balance_test`, `production_ui_test`, `production_test` | Rebuilds and runs all 14 sample `.pck` exports (`tools/sample_packs.gd`), procedural meshes/materials, rigs, speech, builds, and combat tactics |
| `terrain_test`, `architecture_test`, `nav_tiles_test`, `highland_test`, `lod_test`, `site_migration_test`, `site_roles_test`, `encounter_test`, `encounter endurance` | Heightfields, buildings, nav tiles, LOD swaps, save migration, 216,000-step encounter runs |
| `language_test`, `config_test`, `timeline_test`, `tidewatch_test`, `crosswinds_test`, `daylight_test`, `life_test`, `navigation_test`, `memory_test`, `stream_test`, `living_bench_test`, `cli` | Living-region grammar, timeline preview, daylight, schedules, 16,384-prop streaming, 2,048-actor tick benchmark, headless CLI editing (`tools/direct.gd`) |

Run `python3 tools/render_checks.py --report fresh-render.json` with a desktop GL display to verify doorway culling and LOD submission counts ([05J-render.json](measurements/05J-render.json)), and `godot --headless --fixed-fps 60 --script docs/measurements/check_examples.gd` to run the 14 starter example check suites ([05J-examples.json](measurements/05J-examples.json)).

## Runtime limits covered by tests

- `partition_scale_test` reopens and restores a single-file game over 16 MiB, then checks its partitioned version.
- Focused editor loads props on demand; full editing loads the entire graph.
- NPC navigation uses a bounded planar grid search over static footprints and unlocked portals; actors avoid the player and can overlap each other.
- Inactive actors process up to 512 updates per tick, 64 fresh path searches per tick, and 128 path transitions per update, retaining up to 10 seconds of catch-up elapsed time.
- Streaming benchmarks measure data loading and tick budgets, not rendered GPU FPS or VRAM.

## Archived checkpoint evidence

The [checkpoint ledger](CHECKPOINTS.md) and [HTML report](Grove-Progress.html) preserve results from earlier releases. Some tests listed there have since been retired. Use `python3 tools/verify.py` for the current suite.

- **CP10**: [snapshot](checks.json), [release evidence](measurements/10-evidence.json), [Linux install pilot](measurements/10-install-pilot.json), [standalone export](measurements/10-standalone.json), [starter games](measurements/10-first-games.json), [compatibility](measurements/10-compatibility.json), [memory](measurements/10-memory.json), and [graphics](measurements/10-render.json). See [PLAYTEST.md](PLAYTEST.md) for human trials and [CP10-AI.md](CP10-AI.md#verification-scope) for live provider boundaries.
- **CP09**: [archived checks](history/CP09/checks.json), [travel studies](TRAVEL.md), [Lantern Exchange](TRAVEL_EXAMPLE.md), [route inspector](TRAVEL_STUDIO.md), [compatibility](measurements/09-compatibility.json), [render](measurements/09-render.json), and [memory](measurements/09-memory.json).
- **CP08**: [archived checks](history/CP08/checks.json), [level routes](LEVEL_ROUTES.md), [tower climbs](measurements/08-climbs.json), [Tides and Kiln](LEVEL_STUDIES.md), [High Line](LEVEL_DISTRICT.md), [compatibility](measurements/08-compatibility.json), [render](measurements/08-render.json), and [memory](measurements/08-memory.json).
- **CP07 and CP06**: [CP07 checks](history/CP07/checks.json), [component evidence](measurements/07-extensions.json), [CP06 checks](history/CP06/checks.json), and the optional [decision probe](measurements/decision_models.py) ([06-decision-models.json](measurements/06-decision-models.json)).
- **CP05J reference GGUF weights** (unbundled; used for archived live bridge runs in [history/CP05J/checks.json](history/CP05J/checks.json)):

| Local filename | Parameters | SHA-256 |
| --- | --- | --- |
| `qwen15.gguf` | 1.5B (Qwen2.5 Instruct Q4_K_M) | `6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e` |
| `qwen.gguf` | 0.5B (Qwen2.5 Instruct Q4_K_M) | `74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db` |
