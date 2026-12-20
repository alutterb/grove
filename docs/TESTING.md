# Grove verification

## Checkpoint 10 · First release trials

Run `python3 tools/verify_parallel.py --jobs 4 --report ../scale10.json` using Godot 4.8, Python 3.12 and the development tools below. The recovery test uses the archived CP09 partitioned world. Use an unused report path. Point `GROVE_TEMPLATES` to extracted official release templates for native player coverage. Open [the snapshot](checks.json) for the exact inputs and group outputs. Compare its source hash to the current checkout before relying on it.

Run `python3 tools/progress.py` to verify the ledger, [release evidence](measurements/10-evidence.json), [compatibility](measurements/10-compatibility.json), [memory](measurements/10-memory.json), [graphics](measurements/10-render.json) and earlier checkpoints. The script rebuilds the interactive tracker and Markdown ledger from saved observations. It does not rerun the engine. Earlier model results remain tied to the corresponding checkpoint.

The [Linux pilot](measurements/10-install-pilot.json), [export inspection](measurements/10-standalone.json) and [three starter games](measurements/10-first-games.json) are machine tests. Use the [independent trial protocol](PLAYTEST.md) for people and physical hardware. See [AI verification](CP10-AI.md#verification-boundary) for the distinction between protocol tests and live requests. No account is needed for this suite.

## Checkpoint 09 · Resident travel

The [offline scale suite](history/CP09/checks.json) includes eight travel groups. Run it with `python3 tools/verify_parallel.py --jobs 4 --report ../scale09.json` or use the sequential driver below. The [travel studies](TRAVEL.md) and [Lantern Exchange game](TRAVEL_EXAMPLE.md) document export replays. The [route inspector](TRAVEL_STUDIO.md) includes the graphical capture procedure. Supplemental reports cover [compatibility](measurements/09-compatibility.json), [OpenGL](measurements/09-render.json) and [memory](measurements/09-memory.json). The tracker validates these reports and archived evidence with `python3 tools/progress.py`. A new scale report alone does not replace the signed-off set of measurements.

## Checkpoint 08 · Walkable worlds

The [engine report](history/CP08/checks.json) covers the full offline scale suite. The [tracker](Grove-Progress.html#levels) keeps the older evidence under its original release. No local model weights are bundled. The structures role was exercised with supplied JSON and simulated responses. Model quality, per-device budgets and autonomous navigation between floors remain open.

```sh
python3 tools/verify.py --scale --report ../scale.json
python3 tools/verify_parallel.py --jobs 3 --report ../parallel.json
godot --headless --fixed-fps 60 --script tests/levels_routes_test.gd -- /absolute/new/routes.json
godot --headless --fixed-fps 60 --script docs/measurements/tower_routes.gd -- /absolute/new/climbs.json
python3 tools/progress.py
```

The first two commands are alternatives. The published engine run uses three isolated workers. Both drivers use the same group definitions, inputs and acceptance tests. The parallel driver gives each group a separate copy, including the two pack checks. Run the catalog script with a disposable Godot user directory. Choose a new file in an existing folder for each output. The tracker regenerates from the included records and checks their integrity.

- [Physical route checks](LEVEL_ROUTES.md) include closing a doorway and walking beneath an elevated target. [Tower measurements](measurements/08-climbs.json) cover four styles and twelve heights. The inspector screenshot test ran under compatibility OpenGL at 1440 × 900. It passed 52 checks. Retaining each preview sky through the first rendered frame resolved four texture shutdown warnings from rapid scene replacement. [Capture log](measurements/08-studio/capture.log).
- [Tides and Kiln](LEVEL_STUDIES.md) include exported player traces. All 414 sampled positions matched the headless runs. Separate [Tides](measurements/08-tides-ci.json) and [Kiln](measurements/08-kiln-ci.json) reports verify the saved walks under isolated game-only CI. These checks exercise different portions of each design.
- [High Line](LEVEL_DISTRICT.md) includes headless, recorded and separately timed software runs. The frame timings reflect the shared software renderer. They do not predict a physical GPU's performance.
- The additional [compatibility](measurements/08-compatibility.json), [GL](measurements/08-render.json) and [memory](measurements/08-memory.json) reports cover older projects and focused editing. The [ledger](CHECKPOINTS.md) distinguishes individual verified features from system acceptance.

## Earlier releases

**07** added [reusable components](COMPONENTS.md). The [archived full run](history/CP07/checks.json) and [independent Git job](measurements/07-worker.json) use the same staged source. Check [component evidence](measurements/07-extensions.json), [model replies](measurements/07-models.json), [14-project compatibility](measurements/07-compatibility.json), [rendering](measurements/07-render.json) and [peak memory](measurements/07-memory.json). The [interactive tracker](Grove-Progress.html#cp7) keeps the original tests and the observed failures together.

**06** introduced [project memory, cross-scene tracing, consistency review and rehearsals](CONTINUITY.md). The [archived run](history/CP06/checks.json) and [independent private Git job](measurements/06-worker.json) use the same staged input fingerprint. Separate results cover [14-project compatibility](measurements/06-compatibility.json), [rendering](measurements/06-render.json), [memory](measurements/06-memory.json), [English revisions](measurements/06-world.json), [playthroughs](measurements/06-play.json), [physical traversal](measurements/06-walk.json), [Studio](measurements/06-studio.json) and the [deliberate gate failure and repair](measurements/06-review.json). Earlier numbered media and reports retain their original release labels. The current tracker checks their provenance separately.

### An optional model observation

The [local decision probe](measurements/decision_models.py) stages a temporary copy of The Rain Organ, selects `props.pilot1` and asks the same question twice. Only the saved definition of the signal color changes. Neither proposal is applied. With the two test weights loaded in the local bridge, run the following command.

```sh
python3 docs/measurements/decision_models.py qwen15.gguf qwen.gguf
```

In the [four recorded proposals](measurements/06-decision-models.json), the 1.5B model picked up violet and then orange. The smaller model omitted both color changes. Both models suggested a stone texture without being asked. This small observation is excluded from the pass count. Model behavior can vary by prompt, weight and run.

## Run the suite

Run these commands from the folder containing `project.godot` with Python 3 and desktop Godot 4.8 on your path. Supply `--engine /path/to/godot` or set `GODOT` when needed. Node.js runs the optional loopback bridge tests. The default suite works offline without model weights or credentials.

```sh
python3 tools/verify.py --scale --report checks-local.json
python3 tools/verify.py --only studio_test
python3 tools/verify.py --only "play game pack"
```

Each group runs in a fresh temporary copy with a separate home directory and a sample world. Editing, saving, packing and replay tests use this copy. The runner deliberately excludes your current world, installed models, Godot cache, working saves and Node dependencies. The test inputs include the project configuration, engine scripts, test scripts, example fixtures, specialist profiles and the command guides used as test fixtures. The semantic search index, rebuilding script and license also contribute to the source fingerprint. The checkpoint ledger is copied for display and excluded from the source fingerprint so updating it after a verification run preserves replay.

The runner discovers `tests/*_test.gd` automatically. Each script should print a summary containing the word `checks` and exit with zero only on success. Engine script errors also fail a group, even with a zero exit status. `--scale` adds graph and region workloads plus two extended encounter trials. `--live writer.gguf artist.gguf` explicitly enables local calls for model, configuration, brief, production, campaign, rules, world building, partition, editor control, focused object, rigging, acting, planning and atlas specialist tests using the filenames served by [your bridge](MODELS.md). The default test path uses simulated providers. Live model output, timings and GPU behavior may vary.

## Saved game checks and continuous integration

Use [project verification](CI.md) for the saved game and [the private Git worker](GIT_CI.md) for continuous testing. `game_checks_test` exercises parsing, real object and goal assertions, timeouts, quests and partitioned worlds. `checks_studio_test` covers choosing a goal, locating a failed line, revising, saving, reopening, cancellation and concurrent edits. The [rendered capture](measurements/05J-checks-ui.json) contains the original failure and corrected trip. [Independent checks](CI_REVIEW.md) cover altered reports and missing data.

Run the following from the project root. The full worker test runs a separate engine suite. The workflow probe needs PyYAML. The display capture requires a desktop GL environment.

```sh
python3 docs/measurements/git_ci_trial.py --report ../my-git-check.json
python3 docs/measurements/full_ci.py --report ../my-full-job.json
python3 docs/measurements/ci_review.py --report ../my-review.json
python3 docs/measurements/engine_replay.py
python3 docs/measurements/workflow_trial.py
godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 1280x800 --fixed-fps 20 --write-movie /tmp/checks.avi --script tests/checks_studio_test.gd -- --capture
```

### Example suites

Run `godot --headless --fixed-fps 60 --script docs/measurements/check_examples.gd` from the project root. Each of the 14 examples is compiled or loaded into a private world, serialized and reopened. The driver runs the corresponding [four English lines](checks/), renames the referenced object in a duplicate and checks that line two detects the change. It also compares the saved world and suite before and after. The [recorded results](measurements/05J-examples.json) include 56 passed checks, 11 timed player runs and 14 detected renames. The [tracker](Grove-Progress.html#starter-checks) checks hashes of the examples, the suites and the driver before displaying these results.

One of those routes finishes while Mina is speaking. `check_audio_release_test` repeats the exit twice. The test player stops the line and gives the audio mixer time to release the stream before teardown. This occurs after timing the route, so it adds no simulation ticks.

## Planning and player tests in 05J

[Plan & test](PLANNING.md) has four test groups. `planner_test` checks ordering, protection, repair and delegation. `plan_model_test` exercises the optional local interpreter. `plan_play_test` checks paths against collision geometry. `plan_studio_test` covers preview, blocked Apply, revision and history. The command-line checks cover preview and approval. With `--live`, both planning groups that use inference use the first model.

The [offline challenge](PLAN_TRIALS.md), [cumulative local-model challenge](PLAN_LIVE.md) and [36-revision trial](PLAN_LONG.md) have separate probes. The local-model report includes all fourteen additions reconstructed from recorded replies, checked against the original proposal fingerprint. Draft hashes cover the current Godot representation. Reopening JSON can change numeric types. The probes compare reopened records with the parsed proposal and compare hashes at the same point in each run.

The [editor check](measurements/05J-plan-ui.json) and [rendered game](measurements/05J-plan-film.json) have identical input trace signatures. The [recording](measurements/05J-return.webm) shows the player at 20 frames per second. The simulation runs at 60 physics updates per second. Reproduce the captures in a disposable copy with a desktop display.

```sh
godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 1280x800 --fixed-fps 20 --write-movie /tmp/grove-plan.avi --script tests/plan_studio_test.gd -- --capture
godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 1280x800 --fixed-fps 20 --write-movie /tmp/grove-walk.avi --script docs/measurements/plan_capture.gd
```

## Performance and timing in 05J

The [performance trial](PERFORMANCE_TRIAL.md) covers start and stop transitions, planted feet, attachment points, speaker changes and playback. The [alignment study](ALIGNMENT.md) describes the separate acoustic measurements. Keep the counts of matched and unmatched boundaries together when interpreting the timing results.

- `face_rig_test` compares morphs across six character fittings. `performance_trial_test` combines locomotion, attachments and audio. For [desktop GL results](measurements/05J-face-gl.json), use the first two commands below.
- `phonemes_test` exercises timing, cache integrity and fallback. `expression_english_test` covers scoped English, validation, history and playback. `acting_specialist_test` adds live local requests when enabled.
- `performance_studio_test` edits an applied example and compares the original to a draft. The [Studio capture](measurements/05J-voice-ui.json) advances the sound cursor at exactly 24 frames per second. The [comparison](measurements/05J-signal.webm) pairs two crops with the source audio. The packed player and trial separately check the live mixer.

```sh
godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 480x300 --fixed-fps 60 --script tests/face_rig_test.gd
godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 480x300 --fixed-fps 60 --script tests/performance_trial_test.gd
godot --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 24 --write-movie performance.avi --script tests/performance_studio_test.gd -- --capture
python3 docs/measurements/voice_timing.py --check docs/measurements/05H-voice-timing.json
python3 docs/measurements/shipped_timing.py --check docs/measurements/05H-shipped-timing.json
```

The acting test sends its four cases to the first model in the argument list. The full run used the 1.5B model first. A [separate repeat](measurements/05J-acting-small.json) passed the same four cases with the 0.5B model first. The tracker counts these as one test group. With the same local bridge running, use `python3 tools/verify.py --only acting_specialist_test --live qwen.gguf qwen15.gguf --report small-acting.json` to repeat it.

## Checkpoint 05J evidence

The [automated report](history/CP05J/checks.json) uses Godot 4.8 stable and a local CPU model bridge. Its model arguments refer to two Qwen2.5 Instruct GGUF files, quantized Q4_K_M. No model weights or account credentials ship with the engine. To compare a live run, load both models as described in [model setup](MODELS.md) using the same local filenames.

| Local filename | Parameters | File SHA-256 |
| --- | --- | --- |
| `qwen15.gguf` | 1.5B | `6a1a2eb6d15622bf3c96857206351ba97e1af16c30d7a74ee38970e434e9407e` |
| `qwen.gguf` | 0.5B | `74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db` |

```sh
python3 tools/verify.py --scale --live qwen15.gguf qwen.gguf --report local-results.json
python3 tools/verify.py --only "encounter endurance"
python3 tools/verify.py --only highland_test --replay docs/checks.json
```

The three terrain and geometry renderer groups in the tracker come from [the GL report](measurements/05J-render.json). The tracker combines both reports and checks that the occlusion script still matches the recorded probe. The graphics driver ran in software. These checks cannot establish a hardware budget. The [previous ledger](history/CP05F/checkpoints.json) and [previous report](history/CP05F/checks.json) are preserved for comparison.

## Materials and streaming

The [guide](TEXTURE_STREAMING.md) describes the example, commands, accounting and scope. The [Echo Kiln trial](SURFACE_TRIAL.md) lists the route and exact edits. The standard automated groups include the following checks.

| Group | What the test verifies |
| --- | --- |
| `texture_tile_test` | Recipe identity, storage, pixels, seams, normal reconstruction and corruption checks. |
| `texture_jobs_test` | Worker limits, stale data, regeneration and shutdown. |
| `texture_atlas_test` | Shared banks, isolated layers and material restoration. |
| `texture_stream_test` | Nearest choices, distance, mixed tile sizes, compaction, turnarounds and per-frame limits. |
| `texture_english_test` | Commands, validation, review, persistence and undo. |
| `atlas_specialist_test` | Permissions, context, field conflicts, replay and seven live requests with `--live`. |
| `texture_bake_test` | Distinct packed tiles, raw and compressed storage, opt-out and variants. |
| `texture_studio_test` | Real menu, editable budget, inspection, undo, redo, play and a single event changing one shared finish. |
| `surface_trial_test` | Full interaction route, pressure, material readback, portals and save restoration. |

Four additional graphics checks use Godot’s desktop compatibility renderer. Run these commands from the project root with a display. [The GL report](measurements/05J-texture-gl.json) covers the first three. The [Studio recording report](measurements/05J-texture-ui.json) saves frame indices and hashes of the before and after images.

```sh
for scene in texture_atlas texture_stream surface_trial; do
    godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 480x300 --fixed-fps 60 --script tests/${scene}_test.gd
done
godot --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 20 --write-movie glaze.avi --script tests/texture_studio_test.gd -- --capture
```

The separate [scale check](measurements/05J-texture-scale.json) uses `godot --headless --fixed-fps 60 --script docs/measurements/texture_scale.gd` to build and launch a temporary packed game with 6,144 finished gauges. It checks every station with [a fresh player process](measurements/texture_tour.gd). It visits a subset of each station. The cap counts both atlas banks and their mip levels. No test here measures total hardware VRAM.

## Modeling and motion

The [motion guide](MOTION.md) and [Soundhouse walkthrough](MODELING_TRIAL.md) contain the example commands. Each group below runs independently with `python3 tools/verify.py --only NAME`.

| Test group | Coverage |
| --- | --- |
| `fitting_test` | 144 builds at different proportions and scales. Bounds, clothing, item mounts and straight planted ankle drift. |
| `retarget_test` | Four gestures in 72 source, target and hand combinations. Walking, guard and hand constraints. |
| `fitting_english_test` | Proposals from English and Brief, reset, retarget, delete source and undo. |
| `rig_specialist_test` | Strict model scope and four optional live edits. Add `--live qwen15.gguf qwen.gguf` to reproduce them. |
| `geometry_test` | Analytical cost versus actual model surfaces, plus 20,000 placements. |
| `geometry_budget_test` | Exact limit acceptance, overages, saving, undo, export and streamed publication. |
| `lineup_test` | First Light from the Studio menu, view commands, transfer, rejected edits, detail and undo. |
| `modeling_trial_test` | Both Soundhouse revisions, real keyboard movement, colliders, attachments, contact, navigation and interactions. |

The separate [large geometry trial](measurements/05J-cast-scale.json) exercises the motion guide and a 617-line English batch containing 61 performers and 280 props. Run `godot --headless --fixed-fps 60 --script docs/measurements/cast_scale.gd`. The proposal recolors an object at the exact limit, rejects a larger shape, compiles one changed page and reuses 65. The synthetic layout tests accounting and cache limits. It is outside the playable campaign tests.

For the [rendered check](measurements/05J-motion-ui.json), run the following with a desktop display. The recording uses the actual editor at 20 simulated frames per second, with no GUI automation package. It operates on a temporary copy. Find 26 checks and 0 failures in `MOTION_UI`. The motion report includes hashes for frames 102 and 627 from the uncut recording.

```sh
godot --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 20 --write-movie first-light.avi --script tests/lineup_test.gd -- --capture
```

## Focused editing

See the [walkthrough](FOCUSED_EDITING.md) for how to use the editor. These groups run in the standard test suite.

| Test group | Coverage |
| --- | --- |
| `page_lens_test` | Indexed search, spatial queries, cache turnover, malformed records and stale sources |
| `focus_english_test` | Editor configuration, targeting, units, ambiguity and six optional live editor requests |
| `focus_plan_test` | Complete single-object proposals, protected scope, geometry, links and an optional live material edit |
| `page_writer_test` | Streaming validation and comparison to full compilation |
| `focus_store_test` | Verified copying, recovery history, stale writes, corrupt pages and 24-step undo |
| `focus_desk_test` | Godot controls, views, English creation, review, discard, application, export, reloading and conflicts |

Three additional focused editing measurements accompany the main test report.

- [Memory and timing](FOCUS_BENCHMARK.md) compares three pairs of headless Godot processes. Run `python3 tools/focus_benchmark.py --check docs/measurements/05K-memory.json` to validate the stored data. To repeat the measurement on Linux use `python3 tools/focus_benchmark.py --report new-memory.json` with a new path.
- [Cross-genre editing](measurements/05J-focus-examples.json) covers the fourteen small examples. Run `godot --headless --fixed-fps 60 --script docs/measurements/focus_examples.gd`. Each example receives the same English color request on a selected prop. The test checks that only its color changed, compares the full and focused manifests byte for byte and verifies reopen, undo and redo.
- [Rendered UI run](measurements/05J-focus-ui.json) exercises the actual Weather Archive copy, index search, transformation to Northlight, cache eviction and reopening in the editor. The probe creates a temporary world and uses local view preferences for that temporary path. To rerun in a clean profile, use `godot --audio-driver Dummy --rendering-method gl_compatibility --fixed-fps 20 --script docs/measurements/focus_walk.gd -- --capture` with a graphical display. Look for 26 checks and zero failures in the FOCUS_UI output. The release capture used software rendering. The fixed-step recording demonstrates function and cannot establish interactive frame rates.

## World partitioning

The [partition guide](WORLD_PARTITIONING.md) has editor instructions and a settings reference. Each group runs independently with `python3 tools/verify.py --only GROUP`. For example, use `--only partition_scale_test` to regenerate [the 96-station trial](PARTITION_SCALE.md) and its independent export probe. The large sample is optional and the tests generate their own data.

| Group | Checks |
| --- | --- |
| `partition_language_test` | Controlled English, Brief, per-field proposal merging, invalid requests and optionally five live model requests. |
| `partition_store_test` | Format conversion, immutable pages, stale writers, backup recovery, history and playable exports. |
| `page_cache_test` | Read-ahead, cache replacement, error paths and discarding late results. |
| `partition_play_test` | Loading and evicting full records, safe failure for unavailable geometry, save identity and travel. |
| `partition_studio_test` | Review, selection, map, English edit, movement and delivery, save, history and corrupted file recovery. |
| `partition_scale_test` | Large synthetic design, reuse after one edit, moving through streamed cells and 96 portal transitions from a separate packed process. |
| `partition_tools_test` | Command-line compatibility and rechecking the [rendered page trace](measurements/05D-pages.json) against its recorded profiler and budgets. |

Run `python3 tools/partition_compatibility.py --report new-compatibility.json` for the separate [cross-genre test](measurements/05J-compatibility.json). It builds a disposable copy, uses English to repartition each of the fourteen small examples, compares normalized JSON and save identity on disk, then returns to one file. It exports each partitioned game and runs it with a separate Godot process. Nine also run the [interaction probe](../tests/pack_probe.gd). All use eight-meter partitions, 64 KiB target pages, one ring of disk prefetch and live counters. Sky Post keeps an eight-page cache and the other thirteen use two pages. The tracker verifies the source and probe fingerprints before counting this as one additional group.

The [page measurements](PARTITION_TOOLS.md) use a software renderer. The report checks cache counts and behavior. Frame time and memory on target hardware remain open.

## Reproduce a failure

The runner stops at the first failure. With `--report`, it preserves completed results and the failing group's output, commands, statuses and timeouts in JSON. Reports also carry the source and sample SHA-256 fingerprints, engine version, Node version, platform, Python version, requested flags and skipped groups. `<run>` denotes the temporary directory. The local Godot executable is represented by `godot`.

```sh
python3 tools/verify.py --replay checks-local.json --report reproduced.json
python3 tools/verify.py --replay checks-local.json --only graph_test
python3 tools/verify.py --only graph_test --scale --report after-fix.json
```

The first command selects the failed group. Use `--only` for any group recorded in the report, including a successful one. Replay reads the group name and scale setting, then rebuilds the commands locally. It never executes command text from a report. A changed source fingerprint or engine version stops replay. The bridge group also requires the recorded Node version. To replay live tests, repeat the original `--live` arguments explicitly. After changing the code, use `--only` without `--replay` and select any desired flags again. For setup failures, correct the environment and repeat the original command.

The `replay` group creates a disposable failing test that edits its private world, captures the same failure twice, verifies the original bytes are intact and refuses replay after the source changes. Run `python3 tools/verify.py --only replay` to check this behavior independently. A passing rerun of another group can indicate a timing-sensitive failure. Preserve the first report for comparison.

## Continuous integration

The [project check driver](CI.md) runs the saved game checks before engine tests. Use `--game-only` to limit a job to the saved game. The [private Git worker](GIT_CI.md) and the optional GitHub workflow call this same driver. The local worker and automatic failure recovery have been exercised. GitHub service operations remain unverified.

## Campaign verification

| Group | What it checks |
| --- | --- |
| `campaign_test`, `campaign_ui_test` | Live timer change with `--live`, isolated edits, explicit priority rules, sources in prompts, read-only audit controls, damage and recovery from the player menu. |
| `saves_test` | 30 simulated days, 390 automatic writes, 30 session restores, two migrations, older save envelopes, interrupted writes and incompatible revisions. |
| `locale_test` | Alternate lines, regional translation fallback, choices, revised speech, reload, interruption and packing. Full audio testing needs FFmpeg with Flite. |
| `lore_test` | Explicit timeline facts, source conflicts, protected exceptions, selective repair and a large indexed fixture. |
| `audit_test`, `fuzz_test` | Objective dependencies, stranded branches, repeat payouts, randomized state transitions and replay. |
| `garden_test` | Load Prism Garden in the real editor, shorten a deadline, play with keyboard input, fail, retry, recover the previous timeline and upgrade its save. Use `-- --capture` to lengthen the reading pauses. |
| `deadlines_test`, `residents_test` | Objective suspension, retries, day-long schedules, witness distance, memory and changed priorities. |
| `exchange_test`, `diplomacy_test` | Two build paths, inventory caps, buyback, crafting, multi-hop reputation and faction effects. |
| `ik_test`, `semantic_test` | Ground and hand contact samples, related-word ranking, stale references and protected exceptions. |
| `specialists_test` | Four constrained command translators. The live mode runs one request per role through a local model and compares the entire result to an English reference. |
| `walkthrough_test`, `endurance_test` | Unseen obstacle courses, physical rejection of an enclosed target, replay, keyboard traversal, timed route parsing and repeated state comparison across saves. |
| `profile_test` | Gate evaluation and verification of an existing [rendered trace](PROFILE.md). The suite does not launch a fresh graphics benchmark. |

[Campaign tools](CAMPAIGN.md) explains how to reproduce the additional runs. Passing the harness tests verifies that it detects failed performance limits. It does not imply that the device passed those limits.

## Production assets and systems

`python3 tools/verify.py --only samples` rebuilds all fourteen small packs in a disposable directory. It opens Night Signal, Glaze Study, First Light, Sky Post, Ridge House, Prism Garden, Sun Archive, Relay Arena and Signal Atlas from outside the project with the stock engine. Night Signal checks two speakers, expression changes, Spanish captions and a conditional recording. Glaze Study checks a shared tile, a single E interaction and loading from baked layers without runtime generation. First Light checks fitted motion, a hand attachment and a triggered goal in the exported world. The external probe reads the packed resources, checks the absence of editor settings, listens for both speakers and tests an event-driven surface change. It also chooses a player build and equips a weapon in the arena. Sky Post checks the live runtime page layout in the packaged game. The Ridge House probe loads the raised floor, checks its collision surface and mesh variants, then completes the linked interactions. The Prism Garden check verifies that the index stays out of the export and that a witness, two purchases and crafting lead to a completed goal and an alliance. The Signal Atlas probe checks for excluded author facts, hears an alternate line, selects Spanish and restores named and automatic snapshots across a portal. The bundled museum clips work without a synthesizer. To regenerate all the sample games in a different folder, run `godot --headless --script tools/sample_packs.gd -- res://sample-output`. This replaces matching packs in the destination.

| Group | Scope |
| --- | --- |
| `forge_test`, `finish_test` | Generate and revise shapes, validate a limited static GLB import, test collision and navigation, examine material maps, seams, cache limits and runtime changes. |
| `rig_test`, `speech_test` | Exercise skin weights, shared animation, three body profiles, synthetic English speech, interruption, branching and line restoration. Full synthesis requires FFmpeg with Flite. Without it, the speech test reports a skip for new clips. |
| `archive_walk_test` | Use the first-person controller to speak with two actors, restore a conversation and finish a peaceful puzzle. |
| `builds_test`, `tactics_test`, `balance_test` | Check progression and ammo state, compare preset paths, exercise moving projectiles and squad decisions, then repeat a controlled encounter per profile. |
| `production_ui_test`, `production_test` | Inspect the editor’s material and pose controls, import and undo a model, allocate custom points, reject out-of-scope model edits and optionally perform a two-specialist live edit. |

The [balance command](TACTICS.md) runs a stationary aiming policy against the live game controller. The results depend on the authored map, weapon and duration. The current experiments do not qualify campaign difficulty, terrain, device performance or unobserved player strategies.

## Hills, interiors and geometry

| Test | What it verifies |
| --- | --- |
| `terrain_test` and `architecture_test` | Terrain samples and physical hits, full-size tiles, door and window rays, editor cutaway, meter-based sizing and site validation. |
| `nav_tiles_test` | Tile reuse, eviction, grade detours, passages, state changes, schedules and portal locks. |
| `highland_test` and `walkthrough_test` | A studio edit and keyboard playthrough, plus independent objective search on Ridge House. |
| `lod_test` | Procedural mesh variants retain their interaction, collision and material changes. |
| `site_migration_test` | Saves survive cosmetic changes and remaps. Blocking geometry revisions are refused. |
| `site_roles_test` | Three single-record proposal scopes, including exact world comparison in live mode. |
| `encounter_test` and `encounter endurance` | Short replay trials and 216,000 fixed physics steps across two layouts, with additional setup and restores. |

For a machine with a desktop display and GL support, run `python3 tools/render_checks.py --report fresh-render.json`. This separate check reads Godot's real submission counters for a doorway and three mesh distances, then checks vegetation placement. Compare [the recorded results](measurements/05J-render.json). This measures culling and geometry only. See [the frame-time guide](PROFILE.md) for performance measurements.

## Living regions

All of the following tests run in the disposable project. The full report also records the host and the output for each group.

| Group | What it exercises |
| --- | --- |
| `language_test`, `config_test` | The three documentation examples, special characters and times, invalid edits, model permissions, role conflicts and graph references. The live configuration check makes two local requests. |
| `timeline_test` | Native editor controls, isolated advance, actor inspection, hourly standings, undo and discard. |
| `tidewatch_test`, `crosswinds_test` | Natural-language input, the real first-person controller, cell boundaries, clock pause, restore, on-demand and delayed solutions. All four optional modules are disabled. |
| `daylight_test` | Clock-driven light, sky, fog, daily wrap and large flat terrain. |
| `life_test`, `navigation_test` | Moving actors, doors, blocked destinations, rotated obstacles, offscreen work, flag interruption and catch-up. |
| `memory_test` | Save integrity, cross-version migration, actor and zone ID changes, one-hop faction updates and rollback. |
| `stream_test` | Cold spawn, background batches, negative coordinates, collision safety, actor transfer, enemy remount, restore, interrupted jobs and a 16,384-prop sprint. |
| `living_bench_test` | Compare 2,048 actors ticked every frame with 64 active and 1,984 updating in coarse intervals. Check time-correct positions when all actors return. |
| `cli` | Commit a validated Tidewatch brief, change just the rate, build a pack and start it with no editor project in the working directory. |

### Interpret the numbers

The streaming workload creates a 128 × 128 grid of simple boxes, cell size 16 m, one active ring, two prefetch rings, budget three. Boot excludes generating and parsing the design. Loads and evictions are cumulative across one zone visit. The model count is measured at the end of the sprint. A promotion hit means data was already cached for an entering cell. The worker prepares immutable prop data and transforms. Main-thread nodes, meshes, physics bodies and their removal can still stall a frame. The budget caps new models after spawn. The safety check can hold movement when a nearby collider is still pending. Initial loads, portals, saves restored into play, missed prefetches and the editor have separate costs.

The actor workload runs 180 fixed updates at 60 Hz on straight paths with a schedule reversal during the run. It excludes scene rendering, mesh generation and physics. Update counts include attempts deferred by the path budget. Inactive actors still receive a lightweight scan, and some have pending motion at the measurement boundary. Every expected position is checked after promotion. Timings and the Godot static memory counter vary with the build and host. Neither test measures rendered FPS, GPU memory, a dense crowd or a long campaign.

### Runtime boundaries

Single-file projects have a 16 MiB limit. A partitioned revision can span 128 MiB including the index and manifest. Full editing retains the full graph. Focused editing loads props on demand. During play, global records, the compact routing index, active prop records and rendering resources consume memory outside the page cache. The spatial index is built on zone entry. Streamed objects may appear at a cell boundary. NPC paths use a bounded planar search over static footprints and eligible portals. Actors avoid the player, but can overlap one another. A complex detour can exceed the search budget. A moving actor can retain up to 10 seconds of elapsed time. Ordinary inactive work is capped at 512 updates per tick with 64 fresh route calculations per tick and up to 128 path transitions per actor update. Flag transitions can flush prior intervals separately. The clock continues during catch-up and stops in menus. Enemy pursuit pauses on eviction. Enemy position survives remount in the same visit, while health, defeats and collected pickups persist across saves.
