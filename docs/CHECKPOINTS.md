# Grove · Capability ledger

Checkpoint 11 · 2026-12-19. 218 specific capabilities verified. 10 of 17 complete systems meet their production acceptance tests.

Click + Object. Hold Shift and drag the cube with the left mouse button. In English mode, enter “Turn this cube into an art classroom with a table and four chairs.” Choose Preview, then Apply. Select a chair and enter “Color it red.” Preview and apply the change.

174 automated groups passed in CP11. Supplemental studies through CP10 are historical.

5 enhancements · 8 tracked open items · 0 prior gaps closed

## Verified in this checkpoint

- **G01 · Place objects with the cursor**  Hold Shift and drag an object with the left mouse button. Hold Ctrl to snap or press Esc to cancel. Drag on empty space with Shift to pan the camera. Evidence · stage_gizmo_test, room_studio_test
- **G01 · Move a room and its contents together**  Move, lift or turn a room to carry its props with it. Changing the footprint adjusts their spacing. Select a prop to edit it independently. Evidence · room_group_test, stage_gizmo_test, room_studio_test
- **G02 · Resize a cube on each axis**  Drag Width, Height or Depth. The rendered box, collision shape and route checks use the new dimensions. Evidence · stage_gizmo_test, box_size_test
- **G02 · Turn a cube into a furnished room**  The room keeps the cube’s ID and position. Each furnishing gets a unique ID, including repeated objects. The room can use different floor and wall finishes. Evidence · room_design_test, furniture_test, box_size_test, room_studio_test
- **G10 · Preview a model’s room layout**  The model can describe room dimensions, doors and individual items in room coordinates. Grove checks the layout and assigns IDs before applying the proposal. Tests used scripted replies. Evidence · room_model_test, room_design_test

## Verification highlights

- **Drag behavior**  An ordinary left drag orbits in 3D. Holding Shift while dragging an object keeps the camera still. Canceling restores the preview. Evidence · stage_gizmo_test
- **Repeated objects**  Two copies of one item get distinct IDs. An edit can target one copy without moving or replacing the other. Evidence · room_design_test, room_studio_test
- **Custom objects**  For an unfamiliar item, the offline editor creates a named placeholder. A model can provide a custom shape made from parts. Evidence · furniture_test, room_model_test

## Outstanding work

**G01 · World**

- Pending qualification · Traverse a densely authored district on target hardware. Check collision, actor continuity, frame-time percentiles and memory at cell boundaries.

**G10 · AI specialists**

- Pending qualification · Human review of fresh multi-scene requests and long-running edits. Verify that inferred interactions and repairs match the author's intent and preserve unrelated work over many revisions.

**G13 · Quality assurance**

- Rendered CPU/GPU budgets, memory and streaming traces

**G14 · Asset production at scale**

- Optional model benchmark · Reliably turn short free-form briefs into visually faithful parts using a local model
- Pending qualification · Independent art review of unfamiliar briefs, including surface seams, materials and collision quality. A dense scene still needs profiling on physical target hardware.

**G15 · Long campaign consistency**

- Pending qualification · Independent review of long-range narrative or simulation consequences after revisions. The Rain Organ primarily exercises a chain of rooms with recurring branches.

**G16 · Engine extensibility**

- Extend custom components beyond prop interactions and fixed updates to other events, scene objects and physics.
- Pending qualification · New behaviors are limited to the available inputs and outputs. Arbitrary Godot APIs and arbitrary source execution remain outside this implementation. Evaluate unfamiliar requests and independent games with their creators.

**G17 · Public release**

- Run clean installs, reopen, upgrade, export and play on Windows x64 and both Apple silicon and Intel Macs.
- Verify live ChatGPT consent, an account model, a proposed edit, model limit handling and disconnection with a willing tester.
- Observe independent creators making and exporting three kinds of game. Record the first-play time, aim for under ten minutes and reproduce blockers.
- Sign distribution builds and complete macOS notarization. Verify the downloaded packages on clean operating systems.
- Publish the reviewed source, release checksums, support and private reporting channels. Complete a moderated issue and update cycle.
- Pending qualification · A public release still needs signed downloads, account and device trials and a staffed support path.


## Checkpoints

- **01 · Playable Godot foundation** — Closed 2026-12-18  
  Rebuild the sample from English, inspect and commit changes in Godot, walk through combat and dialogue to three distinct endings, and load an exported game pack.
- **02 · Author a district from a brief** — Closed 2026-12-18  
  Coordinate specialists over a multi-zone brief, validate typed objectives, run the generated quest, show a repair and retain saves across a revision.
  The director generated an interactive route and delegated changes to a sign. The delivery brief generated a quest, detected two missing return passages and repaired them. A test resumed the same delivery after an approved world edit and completed it with a single payout.
- **03 · Living regions** — Closed 2026-12-18  
  Stream adjacent cells, schedule navigable actors, simulate optional factions and benchmark active and inactive regions. Verify that a world without RPG mechanics works through the same loading path.
  A signal redirected a guide toward the harbor. The player saved, restored and followed across three cell boundaries. A separate weather puzzle could be solved by syncing two stations or waiting until 09:00. Synthetic tests measured streaming and offscreen updates separately.
- **04 · Production assets and systems** — Closed 2026-12-18  
  Edit original rigged and textured assets, voice scenes, support multiple builds and test tactical encounters.
  The editor changed geometry, materials, a rig and speech. A conversation changed a surface and survived save and reload. Pilot and Warden cleared the same controlled encounter twice each. Separate Godot processes ran both new game packs without the editor or a local model.
- **05 · Campaign qualification** — In progress   
  Run multi-hour campaigns on target hardware, verify migrations and consistency, reproduce regressions and close each remaining acceptance test.
  05A added campaign tools. 05B and 05C closed ten feature tasks and combat passed acceptance. 05D added world partitioning. 05E reduced memory use for single-object edits. 05F passed the modeling trial. 05G passed the texture trial. 05H passed the animation trial. 05I added coordinated planning and physical draft tests. 05J verified continuous testing and recovery on a private local Git host. 05K added a production trial for collections and GLB export. The expanded tracker separates the earlier modeling and quest tests from evidence required at full production scale. 05L removed the code requirement for new families of static props described in structured English. The local interpretation trial exposed a separate need to verify that a draft actually matches a short brief. In 05M, six editable static designs retained their materials and fitted collision on transfer. Short-prompt fidelity, hardware budgets and the campaign audit still need evidence.
- **06 · Large-scale game production** — In progress   
  Author and revise hundreds of interdependent scenes or storylines. Replay representative branches and old saves. Check persistent consequences, exceptions, inaccessible content and unrelated changes.
  The engineering trial passed. In the 243-scene example, local edits respected deliberate exceptions and migrated saves reached both endings. Independent review of a less repetitive project remains open.
- **07 · Engine extensibility** — In progress   
  Independently author, verify, save and ship unfamiliar gameplay across several game types, including event and scene interactions beyond the current component interface.
  The first component workflow passed its engineering checks. Other event types, general scene scripting and independent qualification remain open.
- **08 · Multilevel worlds** — In progress   
  Author and revise a walkable district in natural language. Verify traversal, vertical interaction, saves, navigation for autonomous characters and performance on target hardware.
  Player and resident traversal, editing, saves and exports passed their fixtures across checkpoints 08 and 09. Target-device performance still needs qualification.
- **09 · Resident routes between floors** — Closed 2026-12-19  
  Author actor movement in English. Navigate connected floors and gated portals, catch a broken path, save on a slope and complete a streamed round trip.
  A path blocked by a closed gate reopened. All 48 tower trips and the exported district route completed. This checkpoint covers authored residents. Dense crowds and physical-device performance remain unqualified.
- **10 · First public release** — In progress   
  Create and share a game from a clean desktop. Confirm native support, account consent, hardware performance, recovery and publication readiness.
  A Linux pilot, three games and test-account simulations passed. External creator, native desktop and live account trials are open.
- **11 · Object placement and editable rooms** — Closed 2026-12-19  
  Position a blank cube, describe a room, apply the proposed design and edit one generated item without changing its neighbors.
  Room and item edits retain separate IDs. Public release testing remains open under CP10.

## System status

### G01 · World — Partial 

Players and autonomous residents can use stacked floors, bridges, ramps, stairs and elevated portals. Paths account for clearance and door conditions. Resident height persists through streaming and save restoration. Actors can share a space with one another. Enemies still use their own movement. Use Shift and left-drag to place objects. Moving a room also moves its contents.

- [x] Portal-linked zones · CP01 · 2026-12-18
- [x] Active region unloading · CP01 · 2026-12-18
- [x] Old count limits removed · CP01 · 2026-12-18
- [x] Four environment presets · CP01 · 2026-12-18
- [x] Distinct oasis and industrial landscapes · CP02 · 2026-12-18  The same renderer produces a meadow, a factory skyline, a desert or an empty sky. Playable ground remains flat. Evidence · habitat_test, art_test, district_walk_test
- [x] Asynchronous cell streaming and prefetch · CP03 · 2026-12-18  Within a zone, a worker prepares neighboring prop data and transforms. Godot mounts active models in batches and unloads distant ones. Initial entry and missed prefetches can still block. The source document remains in memory. Evidence · stream_test, tidewatch_test
- [x] Clock-driven lighting and expanded flat zones · CP03 · 2026-12-18  The same clock controls outdoor lighting and the editor preview. Sunrise is at 06:00, sunset at 18:00. Streamed zones accept coordinates up to ±1,024 meters. Evidence · daylight_test, language_test, timeline_test
- [x] Rendered cell traversal with trace capture · CP05A · 2026-12-18  One outdoor route crossed nine boundaries in 180 rendered frames. All 27 entering cells were prepared, with zero movement holds. The software renderer missed two timing limits. Evidence · profile_test, stream_test
- [x] Editable heightfields, biomes and traversable interiors · CP05C · 2026-12-18  A zone supports five biomes and up to 64 named hills, basins, flat sites and paint patches. Ground collision, player movement and object placement share one surface. The player walked from the valley into a two-room lodge and restored a hillside save. Evidence · terrain_test, architecture_test, highland_test, render_terrain, samples
- [x] Navigation tiles, occlusion and mesh levels of detail · CP05C · 2026-12-18  Actors follow slope limits and openings using a bounded tile cache. Solid walls can hide geometry in Godot. Procedural meshes with 12–64 sides can switch among three detail levels. These checks cover visibility and geometry, with frame timing still open. Evidence · nav_tiles_test, lod_test, render_occlusion, render_lod, architecture_test
- [x] World partitioning beyond a single 16 MB document · CP05D · 2026-12-18  A 96-zone world with 6,241 objects exceeded the previous 16 MiB file limit. Grove opened, edited, saved and exported it. The packed player visited all 96 stations. A partitioned revision can occupy up to 128 MiB of encoded data, with a separate 16 MiB limit per file. Evidence · partition_scale_test, partition_store_test, partition_play_test
- [x] Background page reads and bounded cache · CP05D · 2026-12-18  The runtime indexes prop locations and loads full records on demand. A worker reads nearby pages. Tests covered rapid direction changes, stale results, eviction, negative coordinates and failures. Shared data, mounted objects and active reads use additional memory. Evidence · page_cache_test, partition_play_test, partition_tools_test
- [x] Interactive partition map and live page counters · CP05D · 2026-12-18  Preview a new cell size, select a cell or a remote object, inspect the cache during travel and undo the layout. With model streaming on, the partitioned editor bounds the 3D preview around the selection. The change list shows 80 items per page. Evidence · partition_studio_test, samples, walkthrough_test
- [x] Indexed editor with a zone atlas and local 3D preview · CP05E · 2026-12-18  The editor browses a zone atlas and cell maps without loading object pages. English controls select an object by name or ID, limit nearby models and adjust the editor cache. Switching back to full editing restores the complete graph. Evidence · page_lens_test, focus_desk_test, focus_render
- [x] Single-object changes without full world expansion · CP05E · 2026-12-18  A selected prop can change shape, surface, name, position or links. A new prop or a deletion also goes through review. An edit outside the selected scope is rejected. Whole-game and multi-record workflows continue in the full editor. Evidence · focus_plan_test, focus_desk_test, focus_render, focus_examples
- [x] Build structures you can walk on · CP08 · 2026-12-19  Rooms, decks, tunnels, ramps, stairs and bridges have aligned visual and collision geometry. Style, windows, guardrails, doorways, roof, orientation and dimensions are editable. Steps use continuous sloped collision. Evidence · levels_geometry_test, geometry_test
- [x] Fit connections between two surfaces · CP08 · 2026-12-19  Grove calculates the span and direction of a staircase, ramp or bridge between aligned surfaces. Parts remain individually editable after placement. Evidence · levels_english_test
- [x] Assemble and climb a multistory building · CP08 · 2026-12-19  One request produces one to twelve stories with separate rooms, landings and access paths. Keyboard routes reached every top story for all 48 combinations of height and architectural style. Evidence · levels_routes_test, tower_climbs
- [x] Inspect overlapping floors before applying an edit · CP08 · 2026-12-19  Use an orbit view, plan or elevation diagram to select a surface at a given height. Inspect the neighboring surfaces at the ends of a slope and preview an English change. Evidence · levels_studio_test
- [x] Keep interactions and saves on the right floor · CP08 · 2026-12-19  Interaction range, line of sight, custom component distance, portal arrivals and save positions account for altitude. Cosmetic changes can keep compatible saves. Structural edits need fresh checks. Evidence · levels_player_test, levels_examples_test
- [x] Walk through a streamed district on two levels · CP08 · 2026-12-19  High Line contains 8,481 props and 80 residents. A 309.72 m controller run crossed 23 distinct cells and returned on a separate floor. A moving ground resident continued its patrol across eviction and reload. Evidence · levels_district_test, high_line
- [x] Route autonomous characters between floors, across sloped connections and through elevated portals. · CP09 · 2026-12-19  Actors find paths through connected walkable surfaces, subject to door and portal requirements. Opening a gate lets a blocked actor resume. Destinations can share map coordinates and differ by height. Evidence · travel_solver_test, travel_clearance_test, travel_sim_test
- [x] Give a resident a routine on several floors · CP09 · 2026-12-19  Patrol stops, schedules, reactions and goals accept named surfaces and specific elevations. Existing terrain-only routes retain their original behavior. Evidence · travel_english_test, travel_sim_test, travel_portal_test
- [x] Resume a climb after saving or leaving the area · CP09 · 2026-12-19  A save midway up the stairs restores the actor at the saved height. A streamed resident can finish a trip offscreen and return to the upper level. The district test preserved 8,481 props and added a route to an existing project. Evidence · travel_integration_test, district_patrol
- [x] Measure the distance to someone above or below you · CP09 · 2026-12-19  Witness and interaction range account for vertical separation. A short-range witness on a higher floor ignores an event directly below. Range alone does not model acoustics. Evidence · travel_integration_test, travel_sim_test
- [x] Exercise four building styles in one simulation · CP09 · 2026-12-19  All 48 guides reached their highest room and returned to their starting point. Each ran in a separate zone, one per building, with a support check at each simulation step. Evidence · tower_patrols
- [x] Place objects with the cursor · CP11 · 2026-12-19  Hold Shift and drag an object with the left mouse button. Hold Ctrl to snap or press Esc to cancel. Drag on empty space with Shift to pan the camera. Evidence · stage_gizmo_test, room_studio_test
- [x] Move a room and its contents together · CP11 · 2026-12-19  Move, lift or turn a room to carry its props with it. Changing the footprint adjusts their spacing. Select a prop to edit it independently. Evidence · room_group_test, stage_gizmo_test, room_studio_test

**Qualification pending**  Traverse a densely authored district on target hardware. Check collision, actor continuity, frame-time percentiles and memory at cell boundaries.

**Next**  Measure continuity and frame times in a dense district on declared hardware. Test crowd avoidance and more varied connections between structures.

**Closure test**  Traverse a dense authored district and cross cell boundaries without a loading cut. Verify collision, continuous NPCs, bounded memory and frame-time percentiles on declared target hardware.

**Evidence**  `regions`, `graph_test`, `walk_test`, `habitat_test`, `art_test`, `district_walk_test`, `stream_test`, `tidewatch_test`, `daylight_test`, `language_test`, `timeline_test`, `profile_test`, `terrain_test`, `architecture_test`, `highland_test`, `render_terrain`, `samples`, `nav_tiles_test`, `lod_test`, `render_occlusion`, `render_lod`, `partition_scale_test`, `partition_store_test`, `partition_play_test`, `page_cache_test`, `partition_tools_test`, `partition_studio_test`, `walkthrough_test`, `partition_compatibility`, `page_lens_test`, `focus_desk_test`, `focus_render`, `focus_plan_test`, `focus_examples`, `levels_geometry_test`, `geometry_test`, `levels_english_test`, `levels_routes_test`, `tower_climbs`, `levels_studio_test`, `levels_player_test`, `levels_examples_test`, `levels_district_test`, `high_line`, `travel_solver_test`, `travel_clearance_test`, `travel_sim_test`, `travel_english_test`, `travel_portal_test`, `travel_integration_test`, `district_patrol`, `tower_patrols`, `stage_gizmo_test`, `room_studio_test`, `room_group_test`

### G02 · 3D modeling — Closed 2026-12-18

English descriptions can create and revise single-story buildings, fitted humanoids, procedural instruments and static GLB props. Asset counts cover actors, enemies and props in their starting zones. The Soundhouse trial passed on both revisions. This acceptance covers individual models. See G14 for collection production and art review. A selected cube can become a walkable room. Each generated prop has a separate ID.

- [x] Inspectable props with stable IDs · CP01 · 2026-12-18
- [x] Procedural architecture and character kit · CP01 · 2026-12-18
- [x] Model picking and transform editing · CP01 · 2026-12-18
- [x] Generate original meshes from descriptions · CP04 · 2026-12-18  English controls eleven rotational profiles and custom contours with 2–24 points. Dimensions, twist, flutes and side count change generated geometry. Arbitrary buildings and organic meshes need other tools. Evidence · forge_test, archive_walk_test
- [x] Import GLB assets with provenance and collision checks · CP04 · 2026-12-18  Import a single static mesh up to 8 MiB and 8,192 triangles. Grove checks dimensions, indices, attribution, fingerprints and the box footprint. An original 2,776-triangle armillary travels inside the game. Open rings still block movement. Evidence · forge_test, production_ui_test, samples
- [x] Interior and environment construction tools · CP05C · 2026-12-18  Describe and revise a studio, workshop, lodge or gallery. Set footprint, wall height, entrances, windows, a divider, roof and colors. Each building has one rectangular story. Inspect the cutaway and review the terrain underneath before applying changes. Evidence · architecture_test, terrain_test, highland_test, site_roles_test
- [x] Rigging, retargeting, geometry budgets and variations · CP05F · 2026-12-18  Grove humanoids now have independent width and leg controls, two mesh detail levels and one head, back or hand accessory. Four portable upper-body gestures adapt to different proportions. Zone triangle limits count the highest authored detail for every placed model. Evidence · fitting_test, retarget_test, fitting_english_test, geometry_test, geometry_budget_test, modeling_trial_test
- [x] Model counts and enforceable scene budgets · CP05F · 2026-12-18  Use English to cap the triangles in a zone. See the largest contributors and spare capacity. Over-budget proposals are rejected before saving. The focused editor reads complete records in the destination zone and rechecks every capped zone on publication. Limits exclude scenery generated from the environment, effects, shadows and lower detail bands. Evidence · geometry_test, geometry_budget_test, lineup_test, focus_examples, cast_scale
- [x] Resize a cube on each axis · CP11 · 2026-12-19  Drag Width, Height or Depth. The rendered box, collision shape and route checks use the new dimensions. Evidence · stage_gizmo_test, box_size_test
- [x] Turn a cube into a furnished room · CP11 · 2026-12-19  The room keeps the cube’s ID and position. Each furnishing gets a unique ID, including repeated objects. The room can use different floor and wall finishes. Evidence · room_design_test, furniture_test, box_size_test, room_studio_test

**Acceptance evidence**  Soundhouse passed 79 checks with combat, inventory, journal and progression off. Both saved versions supported a 14 m walk through the gallery, correctly placed walls and doorways, hand contact with the instrument, a moving baton and the same three linked interactions. This covers Grove’s native geometry and humanoids.

**Next**  Optional extensions include imported skinned characters, multiple simultaneous accessories, multi-story buildings and closer surface contact for concave props.

**Closure test**  Create a previously unseen building, articulated actor and interactive prop from descriptions. Revise each without breaking the collider, attachments, navigation or links.

**Evidence**  `art_test`, `studio_test`, `english_test`, `forge_test`, `archive_walk_test`, `production_ui_test`, `samples`, `architecture_test`, `terrain_test`, `highland_test`, `site_roles_test`, `fitting_test`, `retarget_test`, `fitting_english_test`, `geometry_test`, `geometry_budget_test`, `modeling_trial_test`, `lineup_test`, `focus_examples`, `cast_scale`, `stage_gizmo_test`, `box_size_test`, `room_design_test`, `furniture_test`, `room_studio_test`

### G03 · Textures — Closed 2026-12-18

Procedural finishes can share isolated atlas layers, use compressed storage and change independently through flags. Studio shows camera demand and Play tracks player demand. The cap applies to mipmapped atlas payloads. Total hardware memory and sustained frame times remain under G13.

- [x] Pattern and tint data in Godot · CP01 · 2026-12-18
- [x] Model-scoped material changes · CP01 · 2026-12-18
- [x] Text-to-texture synthesis · CP04 · 2026-12-18  Eight procedural families use seeded recipes with tint and surface controls. Images are generated locally at 64, 128 or 256 pixels per side. Descriptions use a controlled vocabulary. Evidence · finish_test, production_ui_test
- [x] Seam and UV controls · CP04 · 2026-12-18  Tested tile edges, UV rotation, repeat and triplanar mapping. A poorly authored UV chart can still show a seam. Evidence · finish_test, forge_test
- [x] Physically based albedo, normal, roughness, metallic and occlusion maps · CP04 · 2026-12-18  Five maps change together on a flag, including after remount and save restore. The cache limits base pixels per channel. Live references, mipmaps and GPU allocation are separate costs. Evidence · finish_test, archive_walk_test, samples
- [x] Atlas, compression and streaming budgets · CP05G · 2026-12-18  Props can share two layered texture arrays. The budget counts empty and filled slots with every mip level. A worker reads or builds tiles. Distance, memory, layer count, compression, resolution, upload rate and monitoring are set in English. Evidence · texture_tile_test, texture_atlas_test, texture_jobs_test, texture_stream_test, texture_english_test, texture_atlas_render, texture_stream_render
- [x] Reusable baked surfaces and a live Studio meter · CP05G · 2026-12-18  The atlas inspector shows current allocation, all possible project finishes and the props that share them. The exporter writes each distinct tile once, including conditional variants. The independent Glaze Study player loaded all five from the pack without generating a tile. Evidence · texture_bake_test, texture_studio_test, texture_render, samples, partition_compatibility, focus_examples

**Acceptance evidence**  Echo Kiln passed 270 checks in both headless and rendered runs. The test compared maps, checked seams, changed and restored one finish, and verified shared neighbors through travel and reload. Peak atlas allocation was 174,752 of 180,224 bytes, with at most one layer uploaded per frame. The separate GL isolation probe kept all 7,056 sampled neighbor pixels unchanged.

**Next**  Optional extensions include native GPU block compression, import of artist-authored texture sets, and lower-resolution substitutes for deferred layers.

**Closure test**  Generate a consistent material family, validate all maps and seams, then swap one surface at runtime without changing unrelated assets or exceeding the texture budget.

**Evidence**  `art_test`, `model_test`, `studio_test`, `finish_test`, `production_ui_test`, `forge_test`, `archive_walk_test`, `samples`, `texture_tile_test`, `texture_atlas_test`, `texture_jobs_test`, `texture_stream_test`, `texture_english_test`, `texture_atlas_render`, `texture_stream_render`, `texture_bake_test`, `texture_studio_test`, `texture_render`, `partition_compatibility`, `focus_examples`, `surface_trial_test`, `surface_trial_render`, `texture_scale`

### G04 · Characters — Closed 2026-12-18

Actor decisions now combine schedules, interruptions, travel, personal trust and memories. They continue out of view.

- [x] Patrol and approach response · CP01 · 2026-12-18
- [x] Conversation state and faction membership · CP01 · 2026-12-18
- [x] Navigation around obstacles and through doors · CP03 · 2026-12-18  Actors detour around rotated or scaled static solids and use unlocked portal doors. Search is bounded and planar. Complex mazes can exhaust the budget, and actors can overlap each other. Evidence · navigation_test, life_test, stream_test
- [x] Daily schedules and off-screen simulation · CP03 · 2026-12-18  Actors follow up to 24 daily stops through midnight and unloaded areas. Distant actors update in batches and can carry up to ten seconds of pending movement. Evidence · life_test, living_bench_test, language_test, tidewatch_test
- [x] Interrupt a routine with a world signal · CP03 · 2026-12-18  One Boolean rule per actor can override a route. Clearing it resumes the stop appropriate to the current time. Activity text describes intent. It cannot create arbitrary actions. Evidence · life_test, tidewatch_test
- [x] Individual relationships and episodic memory · CP05B · 2026-12-18  An actor remembers up to 16 recent episodes and retains the last time for up to 32 named observations. Each observation changes trust only once. Detection uses distance within a zone. Walls and gaze are outside this test. Evidence · residents_test, garden_test
- [x] Autonomous goals and reactive NPC decisions · CP05B · 2026-12-18  Actors select the highest-priority eligible activity using remembered events, trust or world flags. Existing duties resume when a temporary goal ends. The journal shows the reason. Activities follow authored rules. Evidence · residents_test, life_test, diplomacy_test

**Acceptance evidence**  A simulated day included an interrupted assignment, travel away, a save and return, and a changed interaction based on the actor’s observations. A separate moving-target test checked the actual location of a witnessed event.

**Next**  Test larger groups, occluded perception and richer cooperative behavior as extensions.

**Closure test**  Follow an NPC through a day, interrupt a job, leave the area and return after saving. Verify that duties, relationships and witnessed events affect later behavior.

**Evidence**  `game_test`, `walk_test`, `state_test`, `navigation_test`, `life_test`, `stream_test`, `living_bench_test`, `language_test`, `tidewatch_test`, `residents_test`, `garden_test`, `diplomacy_test`

### G05 · Dialogue — Closed 2026-12-18

Revised branching dialogue, synchronized mouth movement, alternative speakers and localized subtitles survived interruption, saving, restored play and export.

- [x] Linked dialogue nodes · CP01 · 2026-12-18
- [x] Skill, quest, flag, item and reputation conditions · CP01 · 2026-12-18
- [x] Context-sensitive visible options · CP01 · 2026-12-18
- [x] Character-specific voice synthesis and caching · CP04 · 2026-12-18  Five English voice profiles support pitch, rate and gain. FFmpeg with Flite prepares new speech locally. Packed clips play without a synthesizer. Evidence · speech_test, samples
- [x] Speaker timing, interruption and mouth synchronization · CP04 · 2026-12-18  The active line drives the subtitle progress bar and the jaw from audio energy. Leaving or choosing interrupts it. A reload restarts the saved line. Individual phoneme shapes remain open under G09. Evidence · speech_test, rig_test, archive_walk_test
- [x] Multi-actor conversations · CP04 · 2026-12-18  Dialogue nodes name individual speakers. Two actors, alternate responses, a returning branch and state-based continuation were tested. Evidence · archive_walk_test, speech_test, samples
- [x] Localization and alternate lines · CP05A · 2026-12-18  Author subtitle, name and response translations by language tag. State can switch the line, speaker and English voice. Missing translations fall back to a parent locale or the source. No automatic translation, UI localization or multilingual dubbing is implied. Evidence · locale_test, speech_test, archive_walk_test, samples

**Acceptance evidence**  A voiced conversation was revised, interrupted, restored and replayed with a changed speaker. Tests checked voice selection, regional text and response labels, audio progress and jaw movement driven by the playing clip.

**Next**  Keep the branching, audio and localization checks green. Phoneme shapes remain in G09.

**Closure test**  Generate, revise and replay a branching voiced scene. Verify state-dependent lines, subtitles, speaker identity, interruption behavior and lip timing after reload.

**Evidence**  `walk_test`, `explorer_test`, `english_test`, `model_test`, `speech_test`, `samples`, `rig_test`, `archive_walk_test`, `locale_test`

### G06 · Quests — Closed 2026-12-18

Objective routes can include optional timed attempts and permanent consequences. A failure can reveal a recovery route. The editor checks for single-use steps that cannot be repeated.

- [x] Quest graphs, objectives and terminal states · CP01 · 2026-12-18
- [x] Cross-quest dependencies and rewards · CP01 · 2026-12-18
- [x] Branching history across save and load · CP01 · 2026-12-18
- [x] Composable objective types beyond dialogue and inventory · CP02 · 2026-12-18  Compose five types of events in one sequence. Test eligibility, simultaneous effects, rollback and single payouts. The same events work with all RPG controls disabled. Evidence · goals_test, phrases_test, district_walk_test
- [x] Campaign-scale dependency diagnostics · CP05A · 2026-12-18  A 97-region fixture exercised conditional gates, provider references, cross-region dependencies and stranded branches. The audit states its bounds. Truncated searches leave unvisited paths unknown. Evidence · audit_test, explorer_test
- [x] Automated deadlock and reward exploit detection · CP05A · 2026-12-18  The audit found a stranded branch even though other endings worked. It replayed repeatable positive payouts, distinguished single-use rewards and returned steps for inspection. Logical checks hold time fixed and do not prove all exploits absent. Evidence · audit_test, fuzz_test
- [x] Timed outcomes, failure, suspension and restart · CP05B · 2026-12-18  A goal can start at a chosen object, pause, resume, fail or restart. Success, expiry and retry can change world state. Time survives saves and portals. Retry resets only the attempt, preserving the rest of the world. Evidence · deadlines_test, garden_test

**Acceptance evidence**  A two-region chain completed the independent Visit goal while Beacon was suspended and then expired. Recovery reopened the attempt. Failure and success selected distinct stages, and repeating or reloading the completed route never paid a second time.

**Next**  Continue physical playtests of timed routes. Logical search cannot predict how long a player will take.

**Closure test**  Build a quest chain with optional and failed objectives across multiple regions. Demonstrate recovery and completion routes, mutually exclusive consequences and single payout under repeat visits and reloads.

**Evidence**  `rebuild`, `explorer_test`, `walk_test`, `state_test`, `goals_test`, `phrases_test`, `district_walk_test`, `audit_test`, `fuzz_test`, `deadlines_test`, `garden_test`

### G07 · Combat — Closed 2026-12-18

Combat is optional. A stored result preserves the player and opponent health, inventory, ammunition, rewards and defeated opponents. Scripted attackers and defenders use cover across grade changes and inside buildings.

- [x] Attack and damage resolution · CP01 · 2026-12-18
- [x] Armor, healing, weapon equip and loot · CP01 · 2026-12-18
- [x] Death and save recovery · CP01 · 2026-12-18
- [x] Weapon archetypes, ammo and reloads · CP04 · 2026-12-18  Blade, pulse and bolt profiles control attacks. Ranged weapons consume magazines and reserves. Reloading takes time and can be interrupted. Evidence · tactics_test, builds_test, samples
- [x] Projectile physics, hit regions and status effects · CP04 · 2026-12-18  Bolt motion includes gravity and swept collisions. Region multipliers and timed stuns are configurable. In-flight bolts and unfinished reloads are transient. Evidence · tactics_test
- [x] Perception, cover, encounter groups and tactics · CP04 · 2026-12-18  Drones use field of view, sight, last known position, squad alerts, cover and flanking. Tests use controlled flat layouts. Evidence · tactics_test
- [x] Combat balance simulation · CP04 · 2026-12-18  A repeatable fixed-step simulation compares builds using the game controller, recording shots, hits, health, reloads and time. The stationary policy measures one strategy. Evidence · balance_test, tactics_test
- [x] Repeated interior and exterior encounters · CP05C · 2026-12-18  The optional combat system uses ground elevation for sight, reach and cover. Tests cover windows, interior partitions, slopes, swept projectiles and pursuit. Persistent state survives saves. Opponent transforms, transient attacks and awareness reset when loaded. Evidence · encounter_test, encounter endurance, tactics_test, balance_test

**Acceptance evidence**  Replayed blade and bolt encounters indoors and outdoors. Across two 30-minute simulated trials, 180 exchanges and 36 restores preserved ammunition, health and rewards. This checks scripted outcomes. Human difficulty and large squads remain unmeasured.

**Next**  Repeat these tests when weapon, movement or save rules change. Evaluate balance with players for each game.

**Closure test**  Exercise close and ranged encounters in cluttered interiors and exterior terrain. Verify perception, cover, physics, ammunition, hit regions and persisted outcomes with repeated playtests.

**Evidence**  `walk_test`, `game_test`, `state_test`, `tactics_test`, `builds_test`, `samples`, `balance_test`, `encounter_test`, `encounter endurance`

### G08 · RPG mechanics — Closed 2026-12-18

A team, school or community can share standing with others. Optional prices, build perks and recipes can gate actions in any genre.

- [x] Inventory and item use · CP01 · 2026-12-18
- [x] Weapon and armor slots · CP01 · 2026-12-18
- [x] Speech, repair, combat, XP and reputation · CP01 · 2026-12-18
- [x] Independent combat, pack, journal and progression controls · CP02 · 2026-12-18  All four controls can be turned off. The puzzle requires no inventory, combat, character or quest records. Hidden data remains valid for rules that use it. Evidence · modules_test, brief_studio_test, district_walk_test
- [x] Optional one-hop reputation links and hourly changes · CP03 · 2026-12-18  Signed links and hourly adjustments can unlock an interaction now or later, even with the progression UI off. Independent conflict planning between groups remains open. Evidence · memory_test, crosswinds_test, language_test
- [x] Character creation and point allocation · CP04 · 2026-12-18  Choose one of up to twelve profiles or redistribute a budget across speech, repair and combat. Logical search compares preset paths. Custom allocations require playtesting. Evidence · builds_test, production_ui_test, samples
- [x] Levels, perks and derived stats · CP04 · 2026-12-18  Data-defined XP intervals and level perks change skills, attack or protection. Bonuses are recomputed on restore to avoid double grants. Evidence · builds_test, balance_test
- [x] Merchants, economy and crafting · CP05B · 2026-12-18  Actors or ordinary objects can offer limited stock, buyback and recipes. Stock, station balances, inventory limits and skill requirements are checked on each transaction. Prices are authored. Automatic restocking and dynamic pricing are outside this scope. Evidence · exchange_test, garden_test, samples
- [x] Reputation propagation and faction conflict · CP05B · 2026-12-18  Signed relationships transmit standing for up to six hops with cycle controls. Thresholds and a truce flag publish neutral, allied, conflict or ceasefire states. These can change access, dialogue and behavior. The author specifies each response. Evidence · diplomacy_test, exchange_test, garden_test

**Acceptance evidence**  Maker and Host played the same observatory scenario, reached level two and used different perks to pass a skill gate. Buying components, crafting a lens, choosing an ending and restoring the save preserved stock, earned abilities and rival standings. A second scenario changed access and actor behavior across two zones.

**Next**  Keep trade conservation and relationship tests in the suite. Simulated supply chains and autonomous faction strategy are extensions.

**Closure test**  Play distinct builds through the same campaign. Verify progression, skill gates, perk effects, inventory economy and faction consequences across restarts.

**Evidence**  `state_test`, `game_test`, `walk_test`, `modules_test`, `brief_studio_test`, `district_walk_test`, `memory_test`, `crosswinds_test`, `language_test`, `builds_test`, `production_ui_test`, `samples`, `balance_test`, `exchange_test`, `garden_test`, `diplomacy_test`

### G09 · Animation — Closed 2026-12-19

Fit body proportions, change gestures and props, or direct a speaker or one line in English. The rig combines facial expression with timed lip shapes while walking or standing. The review shows the waveform and offers a neutral comparison.

- [x] Procedural body and facial motion · CP01 · 2026-12-18
- [x] Notice and talk reactions · CP01 · 2026-12-18
- [x] Weapon and drone motion · CP01 · 2026-12-18
- [x] Skeletal rigs, clips and retargeting · CP04 · 2026-12-18  Seventeen bones and skinned clothing share five clips across compact, regular and tall Grove bodies. Retargeting is limited to this family. Evidence · rig_test, production_ui_test
- [x] Blended locomotion, turns and combat transitions · CP04 · 2026-12-18  Distance-driven walking blends into idle, turn, speech and guard states. Planted ankle checks use flat, straight movement. Evidence · rig_test, speech_test
- [x] Foot placement and hand IK · CP05B · 2026-12-18  On three Grove body types, feet meet static steps and slopes, and a selected hand reaches for a nearby prop. Tests include preview, play, dialogue, turning, occlusion and unloaded targets. Moving platforms, fast pivots, two-handed grips and imported skeletons remain outside coverage. Evidence · ik_test, rig_test
- [x] Review and transfer fitted gestures · CP05F · 2026-12-18  Wave, point, salute and bow use independent motion snapshots. The comparison view places up to three performers at a shared scale. Across 72 transfers the tests sampled 10,872 poses. The source can change or be deleted without changing a copy. Evidence · retarget_test, fitting_english_test, lineup_test, motion_render
- [x] Expression and phoneme-driven facial animation · CP05H · 2026-12-19  Seven expressions blend with nine mouth shapes on the built-in humanoid rigs. Named lines inherit the active speaker’s expression unless directed separately. Timed sounds follow the final English waveform. A missing timing track allows a simpler fallback based on volume. Evidence · face_rig_test, face_rig_render, phonemes_test, expression_english_test, performance_trial_test, shipped_timing
- [x] Compare deliveries before applying an edit · CP05H · 2026-12-19  Open the Performance view, scrub the waveform, advance by one sound and compare the current direction with a neutral expression. Night Signal switches speakers, offers Spanish subtitles and includes a conditional fourth recording. The active recording stays in English. Evidence · performance_studio_test, performance_render, samples, partition_compatibility, focus_examples
- [x] Planted feet through stops and turns · CP05H · 2026-12-19  Ground contact now follows the supporting foot when a character starts, brakes or changes direction. The acceptance run measured heels, toes and prop sockets across six body and detail combinations on a level surface with foot placement enabled. Evidence · performance_trial_test, performance_trial_render, retarget_test, ik_test

**Acceptance evidence**  Passed on the built-in humanoids with foot placement enabled on flat ground. Across 4,824 poses the largest measured planted-foot drift was 0.462 mm, within the 1 mm limit. Attachments stayed aligned. Playback followed the timed English tracks through interruptions, save and reload. This test does not certify arbitrary skeletons, terrain or recorded performances.

**Next**  Potential extensions include imported skeletons, additional spoken languages, alignment of human recordings and contact testing on uneven terrain.

**Closure test**  Switch body types, locomotion states, props and spoken lines without foot sliding, invalid attachments or mismatched facial timing.

**Evidence**  `art_test`, `game_test`, `rig_test`, `production_ui_test`, `speech_test`, `ik_test`, `retarget_test`, `fitting_english_test`, `lineup_test`, `motion_render`, `face_rig_test`, `face_rig_render`, `phonemes_test`, `expression_english_test`, `performance_trial_test`, `shipped_timing`, `performance_studio_test`, `performance_render`, `samples`, `partition_compatibility`, `focus_examples`, `performance_trial_render`

### G10 · AI specialists — Partial 

Thirty game-design profiles and one editor-only profile share a configuration file. Focused proposals are scoped to one object. View controls are separate from game data. Pattern-based English works offline. The atlas specialist can change project texture settings independently of object appearance. The acting specialist edits expression and intensity on one named actor or line. Plan & test combines supported instructions across scenes. It shows dependencies and repairs, checks playable routes and commits a reviewed draft as one change. Optional local inference handles constrained tours and assigned specialist work. The structures role can propose English construction commands or structured edits using the active selection. The checkpoint tested the integration with supplied responses. The level, animation, simulation and resident specialists can propose actor placement, routines and reactions on named surfaces. Their response handling has been tested with scripted replies. A desktop setup panel can route a specialist, a team or a plan to a creator’s eligible ChatGPT account, Ollama or a local GGUF bridge. CP10 validated the account flow with simulated responses only. A room proposal can specify a layout and custom assemblies. Grove assigns the IDs.

- [x] Role-specific instructions and permissions · CP01 · 2026-12-18
- [x] Scoped context and local inference · CP01 · 2026-12-18
- [x] Batch review, undo and rejection of stale proposals · CP01 · 2026-12-18
- [x] Plan multi-stage features with specialist handoffs · CP02 · 2026-12-18  A live local director split a sign edit into writing and texture tasks. Explicit role assignments also operated on newly generated records. Workers see previously validated edits. Evidence · brief_test, model_test, brief_studio_test
- [x] Autonomous execution, testing and bounded repair · CP02 · 2026-12-18  Applies to the review draft only. A route failure triggers one return-pass repair for generated links. Invalid worker data permits two retries. Successful routes replay against fresh state. Only the author can approve the revision. Evidence · brief_test, district_walk_test, cli
- [x] Generate a connected trail from a description · CP02 · 2026-12-18  One three-zone description ran through a small local model. Review restored explicit marker colors and shapes. A separate test rejects authoring over an existing world with the Trail pattern. Evidence · brief_test
- [x] Natural-language controls for every living-region setting · CP03 · 2026-12-18  English and Brief support all new settings, routines, reactions and faction rules. A dedicated simulation specialist made two live scoped edits. Each valid proposal still needs author review. Evidence · language_test, config_test, cli
- [x] Rehearse time and movement in a draft · CP03 · 2026-12-18  Advance five or thirty seconds, inspect positions and standings, reset or discard without changing the saved revision. This preview uses a stationary player and coarse steps. Evidence · timeline_test, daylight_test
- [x] Six additional specialist roles · CP04 · 2026-12-18  Sculpting, surfaces, rigging, voices, progression and tactics have distinct instructions and edit permissions. Live queries exercised surface roughness and voice pitch. Other new roles used local validation fixtures. Evidence · production_test, production_ui_test
- [x] Resolve conflicting proposals while preserving author intent · CP05A · 2026-12-18  Conflicting changes stop by default. An explicit team instruction can keep the first or last proposal for one field. The review shows both values. Other fields and permission checks survive. Complex nested settings usually resolve as a whole field. Evidence · campaign_test, brief_test, config_test
- [x] Three campaign specialists with scoped proposals · CP05A · 2026-12-18  Continuity, Translation and Archivist bring the total to 20 roles. A live local model changed one timer. Compiler and permission fixtures exercised the other two new roles. Evidence · campaign_test, model_test
- [x] Four scoped roles for game rules · CP05B · 2026-12-18  Economy and diplomacy may propose their own project fields. Residents and deadlines may edit the chosen actor or objective. Four live local translations matched whole-world references. Mixed handoffs and permission failures were separately tested using controlled replies. Evidence · specialists_test, config_test, garden_test
- [x] Three scoped world building specialists · CP05C · 2026-12-18  Terrain, Architecture and Detail each propose a single English command for one selected field. Live local requests for snow, wider doorways and two distances reproduced the full expected worlds. The compiler rejected unauthorized fields and preserved unrelated records. Evidence · site_roles_test, config_test, model_test
- [x] Partition specialist with scoped English controls · CP05D · 2026-12-18  The 28th configurable role changes partition settings only. Five live instructions set the grid, cache, prefetch distance, page budget and visible monitor. The complete result matched the expected design. Controlled English and Brief also handle turning these features off. Evidence · partition_language_test, config_test, partition_studio_test
- [x] Natural-language editor settings with a separate specialist · CP05E · 2026-12-18  The new view-only specialist accepts search and selection requests, visible object count, preview radius, cache capacity and diagnostics. It receives no game records. A separate game specialist proposed a material edit on the selected object. Both matched the expected outcomes in live local trials. Evidence · focus_english_test, focus_plan_test, config_test
- [x] Scoped character edits through the rigging specialist · CP05F · 2026-12-18  A local model set width, leg length, detail and a colored hand attachment in four separate requests. Validation rejects unrelated fields on recognized single-setting requests. Portable motion transfer uses the deterministic English path. Evidence · rig_specialist_test, fitting_english_test, production_test
- [x] A specialist for project texture settings · CP05G · 2026-12-18  The local model translated seven requests in one review. A replay reproduced all seven values. Tests rejected changes to world pages, mood, geometry, simulation and prop finishes. These targeted prompts leave mixed, open-ended planning unproven. Evidence · atlas_specialist_test, texture_english_test
- [x] Acting specialist for one actor or one line · CP05H · 2026-12-19  The acting role can propose an expression for an existing speaker or line. Grove validates the target and intensity before preview. Two local models each passed the same four requests. Broader mixed requests still need testing. Evidence · acting_specialist_test, expression_english_test
- [x] Reliable mixed requests across long projects · CP05I · 2026-12-19  Verified for supported English requests on partitioned projects. The 36-revision trial retained 768 protected objects through 37 reopens. The live model handled two cumulative additions after 28 prior edits and stopped on an ambiguous name in both runs. Human review remains open. Evidence · planner_test, plan_model_test, plan_trials, plan_live, plan_long
- [x] Inspect a complete plan before saving · CP05I · 2026-12-19  Review each sentence, its prerequisites, assigned roles, exact changes and player results in the editor. A plan applies as one revision. The command line also checks the approved preview against the current world. Evidence · plan_studio_test, plan_render, cli
- [x] Turn prose into a visit sequence · CP05I · 2026-12-19  A local model can extract a journey through two to eight new locations with one interaction at each. Grove checks names and the proposed order before constructing any scenes. Other instructions use the documented commands or explicit specialist requests. Evidence · plan_model_test, plan_live
- [x] Repair an unreachable objective and retest · CP05I · 2026-12-19  Propose missing return passages on an outbound route or, with explicit permission, move one newly added prop. Existing locks stay in place. An unresolved objective or a failed retest prevents applying the plan. Evidence · planner_test, plan_trials, plan_live, plan_play_test
- [x] Route tasks to a structures specialist · CP08 · 2026-12-19  Scope an edit to a selection or create a new structure. The offline compiler, model instructions, response parsing and error handling use the same supported commands. No live model benchmark is claimed for this role. Evidence · levels_english_test
- [x] Give the model a focused way to edit resident movement · CP09 · 2026-12-19  The four roles use selected records, available surfaces and editing conventions. Structured replies and four-role team routing were tested with supplied responses. Live creative interpretation remains unmeasured. Evidence · travel_english_test
- [x] Connect a specialist through a ChatGPT plan · CP10 · 2026-12-19  Opt-in browser setup and a shared model for individual, team and planned edits. Local protocol tests cover identity, consent, model selection, errors and proposal routing. A live session remains untested. Evidence · plan_connection_test, creator_setup_test
- [x] Select a local model without editing a config file · CP10 · 2026-12-19  List available models, test the connection and choose a local service in Studio. Setup was exercised with local fixtures. Weights are separate. Evidence · creator_setup_test, creator_interface
- [x] Preview a model’s room layout · CP11 · 2026-12-19  The model can describe room dimensions, doors and individual items in room coordinates. Grove checks the layout and assigns IDs before applying the proposal. Tests used scripted replies. Evidence · room_model_test, room_design_test

**Qualification pending**  Human review of fresh multi-scene requests and long-running edits. Verify that inferred interactions and repairs match the author's intent and preserve unrelated work over many revisions.

**Next**  Ask a game designer to supply new paragraphs, inspect the changes against each request and record which proposals meet the intent. Keep a refusal separate from a successful build.

**Closure test**  Give one paragraph describing a new multi-location quest. Have the engine plan, delegate, build, run, repair and report it repeatedly on unseen prompts with human review and no unauthorized edits.

**Evidence**  `model_test`, `bridge`, `studio_test`, `workspace_test`, `brief_test`, `brief_studio_test`, `district_walk_test`, `cli`, `language_test`, `config_test`, `timeline_test`, `daylight_test`, `production_test`, `production_ui_test`, `campaign_test`, `specialists_test`, `garden_test`, `site_roles_test`, `partition_language_test`, `partition_studio_test`, `focus_english_test`, `focus_plan_test`, `rig_specialist_test`, `fitting_english_test`, `atlas_specialist_test`, `texture_english_test`, `acting_specialist_test`, `expression_english_test`, `planner_test`, `plan_model_test`, `plan_trials`, `plan_live`, `plan_long`, `plan_studio_test`, `plan_render`, `plan_play_test`, `levels_english_test`, `travel_english_test`, `plan_connection_test`, `creator_setup_test`, `creator_interface`, `room_model_test`, `room_design_test`

### G11 · World memory — Closed 2026-12-18

World facts have source links, time ranges, branches and marked exceptions. Retrieval adds related English terms. Explicit bindings permit selective repairs.

- [x] Search across records · CP01 · 2026-12-18
- [x] Reverse dependencies · CP01 · 2026-12-18
- [x] Missing-reference validation · CP01 · 2026-12-18
- [x] Incoming references and search for typed goals · CP02 · 2026-12-18  Goal references use stable target IDs, so the editor can flag missing targets and navigate to dependent records. Evidence · goals_test, graph_test, brief_studio_test
- [x] Trace actor destinations and reputation links · CP03 · 2026-12-18  The graph indexes destination zones and faction links. It warns when a reaction has no return route. Geometry, timing and locked gates still require playtesting. Evidence · config_test, graph_test, language_test
- [x] Lore facts with provenance and timeline · CP05A · 2026-12-18  Each recorded fact has a source field and fingerprint, a branch and a day range. The editor links back to the source. Games omit the author database on export. Evidence · lore_test, campaign_ui_test
- [x] Contradiction detection and narrative consistency · CP05A · 2026-12-18  Checks cover explicit conflicting values with overlapping dates, stale sources, dependent text and protected exceptions. They cannot catch every inconsistency in free prose. Evidence · lore_test, campaign_test
- [x] Change impact across independent branches · CP05A · 2026-12-18  A proposed change lists impacted facts and dependent fields. Reviewed one-hop repairs retain independent branches and intentional exceptions. An unrelated hand edit blocks replacement. Evidence · lore_test, campaign_ui_test
- [x] Indexed recall over 10,004 facts · CP05A · 2026-12-18  A synthetic campaign exercised names, identifiers, multilingual aliases and a small concept vocabulary. Broader semantic retrieval remains open. Evidence · lore_test
- [x] Semantic search at campaign scale · CP05B · 2026-12-18  An offline English index with 60,608 entries ranks related words and explains matches. It placed 732 intended results in the first five over 1,024 two-clue combinations. The test uses synthetic data and a fixed vocabulary. Review the source before changing a fact. Evidence · semantic_test, lore_test, campaign_ui_test

**Acceptance evidence**  At 10,006 facts, a branch and day query exposed conflicting claims, a stale source and an outdated dependent sign. English edits reduced the three warnings to zero. The deliberate lie, protected wording, sibling branch and future interval were unchanged.

**Next**  Measure recall on previously unseen projects, multiple languages, ambiguous terms and longer passages. Preserve intentional disagreements.

**Closure test**  Seed contradictions and stale references in a large campaign. Retrieve the relevant facts, report causes and repair dependent records without erasing intentional exceptions.

**Evidence**  `graph_test`, `studio_test`, `model_test`, `goals_test`, `brief_studio_test`, `config_test`, `language_test`, `lore_test`, `campaign_ui_test`, `campaign_test`, `semantic_test`

### G12 · Persistence — Closed 2026-12-18

Focused edits reuse untouched pages and can undo or redo through verified manifests. Saves still depend on gameplay content. The full editor remains the route for explicit save migrations. CP10 snapshots preserve a complete partitioned world and its saved game checks. External assets and player saves need separate backups.

- [x] Atomic world edits and backup · CP01 · 2026-12-18
- [x] Game state save and load · CP01 · 2026-12-18
- [x] Corruption detection and world fingerprint checks · CP01 · 2026-12-18
- [x] World revision migration with stable ID remaps · CP02 · 2026-12-18  Author-approved chains of up to 32 revisions remap persistent IDs. Tests cover old saves, exports, stale approvals, incompatible changes and a delivery completed after a revision. Position safety and narrative continuity still require review. Evidence · migration_test, brief_test, brief_studio_test, cli
- [x] Off-screen simulation snapshots, clocks and actor positions · CP03 · 2026-12-18  Save clock, actor zones, positions, reaction state, patrol progress and pending movement. Compatible upgrades can introduce simulation or remap actors and zones. Path caches rebuild on load. Evidence · memory_test, migration_test, life_test, stream_test, tidewatch_test
- [x] Preserve custom builds, ammunition and active speakers · CP04 · 2026-12-18  The save carries the chosen ID, spent points, ammo counts, active dialogue and material flags. Some schema changes require a fresh playthrough. Evidence · builds_test, speech_test, production_ui_test, archive_walk_test
- [x] Multiple named and automatic slots · CP05A · 2026-12-18  Up to six named and six rotating automatic slots per save family, plus the existing quicksave. Time and travel triggers, backup fallback, damaged records and incompatible revisions are covered. Evidence · saves_test, campaign_ui_test, samples
- [x] Long-campaign recovery and upgrade tests · CP05A · 2026-12-18  30 accelerated game days, 390 automatic saves and two approved migrations preserved partial objectives, inventory, equipment, enemy outcomes, mobile actors and faction standings. Recovery tests simulate interrupted writes. Evidence · saves_test, migration_test, memory_test, endurance_test
- [x] Cross-system save and migration coverage · CP05B · 2026-12-18  A live countdown, crafted item, shop balance and witnessed event survived restoration. A cosmetic upgrade preserved the attempt. Changing its duration required a new run. Evidence · garden_test, residents_test, exchange_test, migration_test, deadlines_test
- [x] Preserve saves through compatible site edits · CP05C · 2026-12-18  A doorway save and a hillside actor survived cosmetic changes and explicit renames. Migrations reject changed terrain geometry and new or altered walls that could obstruct a saved position. Designers can still apply the edits and start a new run. Evidence · site_migration_test, migration_test, highland_test
- [x] Project revisions and compatible saves across layout changes · CP05D · 2026-12-18  Grove writes checked, immutable pages before switching the root manifest. Tests covered a stale editor, missing and corrupt pages, backup recovery, manifest history, export and conversion to one file. Changing the storage layout alone preserves save compatibility. Evidence · partition_store_test, partition_studio_test, partition_play_test, migration_test, saves_test
- [x] Streaming validation, atomic publication and exact history · CP05E · 2026-12-18  The writer checks every payload in sequence and uses temporary storage to preserve the existing save identity rules. Tests covered cross-cell moves, creation, deletion, damaged pages, stale projects, 24-step undo, redo, aliases and copying. History retains root manifests. Evidence · page_writer_test, focus_store_test, focus_plan_test, focus_desk_test
- [x] Recover a previous design and its tests · CP10 · 2026-12-19  Keep five verified versions. Review and restore a snapshot of the world, referenced pages and checks. The selected version is rechecked before replacement. Evidence · recovery_test, recovery_studio_test
- [x] Bring a partitioned CP09 project forward · CP10 · 2026-12-19  The archived Lantern Exchange opens and copies with its original pages. Recovery exercises stale revisions, damaged pages, concurrent writes and interrupted updates. Evidence · recovery_test

**Acceptance evidence**  Earlier and later snapshots survived two migrations. Quest, character, inventory and faction state survived, and recovery restored a previous save after damage. Release 05B added restore tests for personal memories, timed attempts and stock.

**Next**  Keep testing old saves and damaged projects. Test concurrent editing and physical power loss separately. Retain old pages while open sessions or history may still refer to them.

**Closure test**  Upgrade a populated campaign, reload older saves and recover from interrupted writes. Verify quest, entity, inventory and relationship continuity across revisions.

**Evidence**  `state_test`, `game_test`, `workspace_test`, `walk_test`, `migration_test`, `brief_test`, `brief_studio_test`, `cli`, `memory_test`, `life_test`, `stream_test`, `tidewatch_test`, `builds_test`, `speech_test`, `production_ui_test`, `archive_walk_test`, `saves_test`, `campaign_ui_test`, `samples`, `endurance_test`, `garden_test`, `residents_test`, `exchange_test`, `deadlines_test`, `site_migration_test`, `highland_test`, `partition_store_test`, `partition_studio_test`, `partition_play_test`, `partition_compatibility`, `page_writer_test`, `focus_store_test`, `focus_plan_test`, `focus_desk_test`, `recovery_test`, `recovery_studio_test`

### G13 · Quality assurance — Partial 

The test suite measures editor memory and provides a reproducible rendered editing route alongside traversal, gameplay, local models and packaging checks. The earlier software frame trace missed two timing goals. The packed texture trial checks atlas payloads at each of 96 arrivals. Real device trials remain open. Separate timing probes measure how closely the generated speech cues track the actual recordings. Draft route tests now run in a private Godot player, including travel time, collision and interaction checks. Game checks now persist in English beside the world. The private Git worker repeats failures and stores reports by commit. The GitHub workflow still awaits a remote service run. Game checks can test supported arrivals and trace a player through named stops and coordinates at specific heights. The Paths inspector previews actor routes and points out a broken leg. A saved Game check can simulate the same trip after an edit. Three beginner games passed editor and keyboard trials on a shared software renderer. Hardware frame times and independent usability remain open.

- [x] Automatic quest route search · CP01 · 2026-12-18
- [x] Regression tests of the playable sample · CP01 · 2026-12-18
- [x] Synthetic region workload and repeated save checks · CP01 · 2026-12-18
- [x] Keyboard traversal of two generated districts · CP02 · 2026-12-18  The two known routes covered 59.9 meters, gate rejection, a wrong-order interaction, a return trip after reloading, and a single quest payout. The route driver uses known coordinates. Evidence · district_walk_test, brief_test
- [x] Failure replay tied to engine and source versions · CP02 · 2026-12-18  A deliberate local failure repeated on an isolated project. A changed source tree was refused. A GitHub Actions workflow is included. Hosted execution has not been verified. Evidence · replay, cli
- [x] Active and offscreen benchmarks with measured work · CP03 · 2026-12-18  Separate headless workloads exercise 16,384 simple props and 2,048 scheduled actors. All actor positions were checked after promotion. Timings are host-specific and exclude rendered frame costs. Evidence · living_bench_test, stream_test
- [x] Play two English-authored worlds with all RPG modules off · CP03 · 2026-12-18  Keyboard tests exercise a continuous walk, save and resume, an immediate solution and a delayed one. A clean process also loads a pack after a command-line clock edit. Evidence · tidewatch_test, crosswinds_test, cli
- [x] Run exported examples with isolated game resources · CP04 · 2026-12-18  Build seven packs from source. Launch the voiced puzzle and the encounter in separate processes outside the project, then verify the embedded voice files, speaker switch, material change, build choice, weapon and ammo. Evidence · samples, archive_walk_test, production_ui_test
- [x] Autonomous 3D navigation on unseen worlds · CP05A · 2026-12-18  A keyboard driver uses live physics to approach targets, avoid obstacles and complete interactions. Ten generated maps, authored routes and a blocked target were exercised. The driver is bounded, mostly flat and does not plan combat or jumps. Evidence · walkthrough_test, endurance_test
- [x] Long sessions and randomized state exploration · CP05A · 2026-12-18  60 seeded sessions across five games exercised 3,840 accepted operations and replayed after serialization. Separate runs exercised prolonged simulated state and continuous movement with recovery. Multi-hour physical hardware testing remains open. Evidence · fuzz_test, saves_test, endurance_test
- [x] Performance limits and reproducible rendered evidence · CP05A · 2026-12-18  The 180-frame trace records model turnover, frame time, memory and CPU render work. The checker correctly flagged two misses and an unavailable hardware GPU metric. Target hardware limits remain open. Evidence · profile_test
- [x] Keyboard play through a timed trading puzzle · CP05B · 2026-12-18  The navigator chose the satchel, two purchases, a crafting action and the flower without manually supplied waypoints. The exported game independently executed the same outcome. An editor-to-play test added failure and recovery. Evidence · garden_test, walkthrough_test, samples
- [x] Keyboard route testing over a heightfield · CP05C · 2026-12-18  The route driver follows terrain with short capsule sweeps and adjusts its aim to the target's height. It completed Ridge House in a stock player controller. A second test applied edits in the studio, passed both entrances, triggered the keeper and restored a save. Evidence · walkthrough_test, highland_test, samples
- [x] Large-world traversal in a separate packaged game · CP05D · 2026-12-18  Weather Archive crossed seven streaming boundaries on foot. A second process verified 96 portal trips and chart interactions with a four-page cache, then restored the survey midway. The generated dataset measures logical correctness on a regular grid. Evidence · partition_scale_test, partition_play_test, samples
- [x] Rendered page measurements and command-line checks · CP05D · 2026-12-18  The profiler accepts English budgets for cached pages, active records, waits, reads, errors, hits and evictions. A 100-frame software-rendered route passed its eight page and movement checks. Five other testing tools accept partitioned designs. Evidence · partition_tools_test, page_cache_test, profile_test
- [x] Cross-genre design and export compatibility · CP05D · 2026-12-18  All eleven example designs retained their data and gameplay fingerprints through partitioning, saving and conversion back to one file. Each partitioned pack opened in a fresh Godot process. Six ran additional interactions. Evidence · partition_compatibility, samples
- [x] Paired authoring memory benchmark and 96-zone browsing trial · CP05E · 2026-12-18  Three pairs of Linux Godot processes compared the same distant edit through reopening. Every resulting design and gameplay fingerprint agreed. A separate tour visited 96 stations with a four-page cache. Evidence · focus_memory, page_lens_test, page_writer_test
- [x] Rendered editing and cold-reopen check · CP05E · 2026-12-18  The rendered Godot interface completed 26 checks including copy, index-only search, partial preview, transformation, apply, undo, redo, cache replacement and reopening. The software-rendered demonstration measures behavior and leaves hardware performance open. Evidence · focus_render, focus_desk_test, focus_store_test
- [x] Rendered review and packed motion regression · CP05F · 2026-12-18  First Light exercises side-by-side comparison, orbit, pause, a failed budget proposal, detail reduction, gesture transfer, undo and redo. All twelve small examples repacked and reopened. Seven have an interactive packed check. Evidence · motion_render, lineup_test, partition_compatibility, samples, focus_examples
- [x] Packed texture checks across 96 zones · CP05G · 2026-12-18  A temporary 6,241-prop world uses 384 distinct recipes on 6,144 gauges. The player checked three nearby tiles and a fourth deferred recipe at each arrival. Each transition released the previous atlas. These were headless trips through arrival areas. Evidence · texture_scale, partition_scale_test, texture_stream_test
- [x] Recorded speech timing checks · CP05H · 2026-12-19  Two reproducible studies compare sound boundaries against independently matched waveform segments. Together they cover all nine bundled recordings and a 75-clip matrix of English voices, speeds and pitches. Unmatched boundaries stay unscored. Evidence · shipped_timing, voice_timing
- [x] Walk a proposed route before applying it · CP05I · 2026-12-19  Godot moves a player with real input and collision checks in a private draft. A failed deadline blocks Apply. The example’s 949 physics ticks, six interactions and final scene matched a separate rendered run. Evidence · plan_play_test, plan_render, plan_film
- [x] Continuous integration with failure reproduction · CP05J · 2026-12-19  A self-hosted worker tested pushes to a private local Git repository. It repeated a failed game check, accepted a corrected revision and recovered the old failure from a separate Git bundle. The full worker also tested a blank project and the offline engine suite. The optional GitHub workflow has only been tested locally. Evidence · git_ci, worker_full, workflow_shell
- [x] Write reusable checks for your game · CP05J · 2026-12-19  Use English to protect a named object, set upper or lower bounds on counts, or require a player to finish a goal or quest stage in time. Checks work on ordinary and partitioned projects. Store up to 32 checks, including four player runs. The tracker includes four ready-to-copy lines per example. Evidence · game_checks_test, ci_review, example_checks, check_audio_release_test
- [x] Find a failed line and test the fix in Studio · CP05J · 2026-12-19  A four-line list tested a saved world. The editor highlighted the missed deadline. After revising and retesting it, the list survived reopening. The game and Undo history stayed intact. The editor rejected stale saves. Evidence · checks_studio_test, checks_render
- [x] Keep game results separate from engine tests · CP05J · 2026-12-19  The driver runs the saved instructions against the committed world before it runs Grove’s engine fixtures. HTML, JSON and JUnit results identify the failure. In the independent review, removing a referenced partition page failed the job and restoring it passed. Evidence · ci_review, worker_full
- [x] Reproduce just the failing engine group · CP05J · 2026-12-19  A private copy of the engine incorrectly rejected an empty project under a zero-prop limit. Automatic and manual replay isolated one failing group. Replay against the fixed code stopped on a source mismatch. A fresh run then passed. Evidence · engine_replay, replay
- [x] Check landing space in English · CP08 · 2026-12-19  Check the landings tests starts and portal arrivals against terrain and authored floors, walls and overhead slabs. Designers may keep intentional drops. It does not prove a walk is possible. Evidence · levels_routes_test
- [x] Catch a blocked door or a wrong floor before release · CP08 · 2026-12-19  A saved walk uses actual controls and measures position, floor contact and elapsed physics ticks. Removing a doorway blocked a previously passing walk. Reaching the coordinates beneath a bridge failed its height check. Evidence · levels_routes_test, route_trials
- [x] Test two game designs in exported builds · CP08 · 2026-12-19  The same tools support a layered exploration game and a timed two-zone run. The exported games were driven with keyboard input in headless and software-rendered Godot. Evidence · levels_examples_test, tides_walk, kiln_walk
- [x] Preview the consequences of moving a bridge · CP09 · 2026-12-19  Inspect a patrol in a proposed or committed world. Follow the actor, compare the height profile and examine the first unreachable stop. A preview can be discarded without changing the saved game. Evidence · travel_studio_test, travel_inspector
- [x] Keep a route working through later edits · CP09 · 2026-12-19  Save an actor patrol, schedule or destination check. Run it after a change to catch missing connections, clearance problems and conflicting routines. Evidence · travel_studio_test, travel_example_test
- [x] Verify two simultaneous paths in an exported game · CP09 · 2026-12-19  Two autonomous actors pass through the same map position four meters apart in height. Ground support was checked for both at every physics tick. Evidence · lantern_exchange, travel_example_test
- [x] Replay a crafting game, a story and a timed trial · CP10 · 2026-12-19  Tin Orchard, Paper Moon and Bell Sprint passed 13 game checks. Four keyboard runs covered crafting, both story endings and a timed challenge. A worksheet records future independent trials. Evidence · first_games_test, software_playtests
- [ ] Rendered CPU/GPU budgets, memory and streaming traces

**Next**  Choose a target device and a dense district. Measure CPU and GPU time, resident memory, page loads, collisions and moving actor continuity under sustained traversal.

**Closure test**  Run generated agents through new maps and campaign branches, save minimal reproductions of failures and flag real frame-time, memory and logic regressions on target devices.

**Evidence**  `walk_test`, `explorer_test`, `regions`, `graph_test`, `district_walk_test`, `brief_test`, `replay`, `cli`, `living_bench_test`, `stream_test`, `tidewatch_test`, `crosswinds_test`, `samples`, `archive_walk_test`, `production_ui_test`, `walkthrough_test`, `endurance_test`, `fuzz_test`, `saves_test`, `profile_test`, `garden_test`, `highland_test`, `partition_scale_test`, `partition_play_test`, `partition_tools_test`, `page_cache_test`, `partition_compatibility`, `focus_memory`, `page_lens_test`, `page_writer_test`, `focus_render`, `focus_desk_test`, `focus_store_test`, `motion_render`, `lineup_test`, `focus_examples`, `texture_scale`, `texture_stream_test`, `shipped_timing`, `voice_timing`, `plan_play_test`, `plan_render`, `plan_film`, `git_ci`, `worker_full`, `workflow_shell`, `game_checks_test`, `ci_review`, `checks_studio_test`, `checks_render`, `engine_replay`, `example_checks`, `check_audio_release_test`, `levels_routes_test`, `route_trials`, `levels_examples_test`, `tides_walk`, `kiln_walk`, `travel_studio_test`, `travel_inspector`, `travel_example_test`, `lantern_exchange`, `first_games_test`, `software_playtests`

### G14 · Asset production at scale — Partial 

Generated objects support portable physically based materials and optional fitted static collision. Authors can select individual parts, revise collections, import maps and transfer editable designs. The starter project still opens with an empty sky.

- [x] Generate a collection in English · CP05K · 2026-12-19  Choose radios, cabinets or plants, a name, a scene, 1–64 objects per line, columns, spacing, position, seed and palette. The first release includes 12 base forms and six palettes. Evidence · atelier_english_test, atelier_gallery
- [x] Protect individual designs during bulk changes · CP05K · 2026-12-19  Edit one object, a collection or all generated assets. Five color channels accept custom colors. A design lock protects a recipe during bulk changes. Placement, gameplay and separate material overrides remain editable. Evidence · atelier_english_test, atelier_geometry_test, atelier_render
- [x] Inspect the actual models in Studio · CP05K · 2026-12-19  Search designs, rotate a preview, switch detail levels and compare proposed edits. A 12-radio review preserved the one locked radio as the other 11 changed. Undo, redo and reopening passed. Evidence · atelier_studio_test, atelier_render
- [x] Enforce geometric budgets at three distances · CP05K · 2026-12-19  An exhaustive count checked 196,608 family and seed combinations. Every next detail level reduced triangle cost. The highest count was 6,708 against the 8,192 limit. These are counts, not distinct artworks. Evidence · atelier_census, atelier_geometry_test
- [x] Rebuild a paged collection without geometry drift · CP05K · 2026-12-19  384 different triangle-position hashes across 1,536 placements. Reopening reproduced all 1,152 meshes. A one-prop change reused 215 of 216 payload pages. The far meshes used 83.24% fewer triangles in aggregate. Evidence · atelier_scale, partition_scale_test
- [x] Export, deduplicate and reopen GLB models · CP05K · 2026-12-19  A 256-object trial produced 754 distinct GLB files across 768 level references. Godot and Blender each opened all 754. A second archive ships with 36 models. Grove shader finishes require a separate material workflow. Evidence · asset_export_test, atelier_exchange, atelier_gallery
- [x] Create new asset families from original descriptions outside the supplied generators · CP05L · 2026-12-19  Structured English now defines a new static shape from named boxes, balls, tapered rods and rings. The drone and harp both compiled from original written drafts. No new shape-specific generator was needed. Short free-form prompts have a separate open task. Evidence · assembly_english_test, assembly_briefs, assembly_gallery
- [x] Arrange components without computing coordinates · CP05L · 2026-12-19  Describe stacked layers by shape, size and color. Grove places a centered solid, a pair of supports or a set of four. Precise commands add relative anchors, rotated shapes, radial patterns and distance-specific details. Evidence · assembly_model_test, assembly_english_test
- [x] Inspect and revise a part in Studio · CP05L · 2026-12-19  Open a small three-part example or six larger designs. Highlight a part, draft an edit and review it in 3D. On Orbit, one change recolored all four blades while leaving the stand untouched. Evidence · assembly_studio_test, assembly_studio
- [x] Propagate revisions without changing gameplay links · CP05L · 2026-12-19  Edit a named part on a collection or explicitly copy a design to an existing object. A locked member stayed unchanged while 63 siblings changed. A linked console was reskinned as a harp, recolored and resized. Pressing E in its exported game still completed the objective. Evidence · assembly_english_test, assembly_scale, assembly_briefs
- [x] Rebuild varied designs at three detail levels · CP05L · 2026-12-19  Six source designs produced 384 distinct sets of vertices at millimeter precision. Reopening reproduced all 1,152 meshes. Across these designs the far meshes used 80.67% fewer triangles. This measures geometry, not frame rate. Evidence · assembly_scale
- [x] Export a working collection of new shapes · CP05L · 2026-12-19  The eight original objects ran in a standalone Godot pack. The three detail levels of each object produced 24 GLB files that were read back in Godot and Blender. All use vertex colors and one gameplay collision box per object. Evidence · assembly_gallery, assembly_exchange, asset_export_test
- [x] Produce and transfer authored material maps and fitted collision for complex silhouettes · CP05M · 2026-12-19  Closed for generated static props. Six designs round-tripped through a Grove ZIP with editable part assignments, texture maps and collision rules. Blender opened all 18 GLBs. A Grove helper restores the fitted shape from custom metadata for Godot. Evidence · portable_gallery, portable_exchange, portable_export_test, portable_import_test
- [x] Direct the surface of one part in English · CP05M · 2026-12-19  Twelve patterns produce color, normal and packed occlusion, roughness and metallic maps at 64 to 512 pixels. Override one named part, a channel or a collection. Locked designs stay protected. Evidence · coating_english_test, coating_test
- [x] Bring your own material maps · CP05M · 2026-12-19  Import three matching PNGs with a source credit. Change tiling, rotation and relief in English. The saved project keeps the maps and credit. Ordinary model context and Studio change previews omit the raw pixels. Evidence · portable_import_test, coating_studio_test, portable_gallery
- [x] Keep openings clear for players and navigation · CP05M · 2026-12-19  Choose a separate collision detail level and exclude individual parts. In a standalone game, the player crossed a gateway twice and stopped against both columns. A computer-controlled actor could plan a direct path through the center. Evidence · fitted_test, arcade_walk
- [x] Inspect a change before saving · CP05M · 2026-12-19  Review the actual maps and move the light in Studio. Compare the visible object with a collision overlay or view the physical shape on its own. Orbit kept its visible blades while their collision faces were removed. Evidence · coating_studio_test, coating_studio
- [x] Verify material and shape reuse across hundreds of designs · CP05M · 2026-12-19  Across 384 pairs, identical objects shared 384 fitted shapes and 1,152 visual meshes. All 3,456 material bindings survived a save and reopen. This headless test measures geometry and reuse. Hardware performance remains open. Evidence · coating_scale
- [ ] Optional model benchmark · Reliably turn short free-form briefs into visually faithful parts using a local model

**Qualification pending**  Independent art review of unfamiliar briefs, including surface seams, materials and collision quality. A dense scene still needs profiling on physical target hardware.

**Next**  Leave interpretation of broad prompts to the chosen model. Treat fidelity as an optional model comparison when a creator specifies a measurable requirement. No creative acceptance rules are imposed.

**Closure test**  Have an independent art reviewer check previously unseen briefs from multiple genres for silhouette, style consistency, repeated motifs, UVs, surface detail, scale and collision. Validate a dense playable scene on declared target hardware.

**Evidence**  `atelier_english_test`, `atelier_gallery`, `atelier_geometry_test`, `atelier_render`, `atelier_studio_test`, `atelier_census`, `atelier_scale`, `partition_scale_test`, `asset_export_test`, `atelier_exchange`, `assembly_english_test`, `assembly_briefs`, `assembly_gallery`, `assembly_model_test`, `assembly_studio_test`, `assembly_studio`, `assembly_scale`, `assembly_exchange`, `portable_gallery`, `portable_exchange`, `portable_export_test`, `portable_import_test`, `coating_english_test`, `coating_test`, `coating_studio_test`, `fitted_test`, `arcade_walk`, `coating_studio`, `coating_scale`

### G15 · Long campaign consistency — Partial 

A large templated project can be built, revised and rehearsed through English. A design decision can follow individual records across sessions. Inspect what a proposed edit would affect, including alternatives that remain valid by design.

- [x] Build and audit a large interconnected campaign through repeated English revisions · CP06 · 2026-12-19  Built an original 243-scene study with 240 speakers, 480 choices and 484 portals. Reopened all 53 accepted changes. After 48 revisions, 894 records had changed and 2,476 were identical. The test uses repeated structures and authored English. Evidence · long_world, long_play, long_walk, production_review
- [x] Save design decisions alongside a project · CP06 · 2026-12-19  Keep general guidance or watch named objects. A change or deletion marks the decision for review. Relevant notes can accompany model requests. Notes stay out of the player build. Evidence · decisions_test, continuity_studio_test
- [x] Trace dependencies across scenes · CP06 · 2026-12-19  Start from a record, flag, fact, stage or decision. Inspect the chain and its reasons, including links that would disappear in a proposed edit. Indirect effects are possibilities. Evidence · impact_test, continuity_studio
- [x] Review inaccessible content and stale references · CP06 · 2026-12-19  An optimistic review found the gate that required an action beyond itself. The edit remained possible. Repair restored all 122 lost scenes. Ordered rehearsals give a second, independent check. Evidence · continuity_audit_test, production_review, long_world
- [x] Describe groups of objects and scenes in English · CP06 · 2026-12-19  Named and numbered series work in English and Brief. The five construction requests and 48 edits expanded to 6,331 instructions. Every accepted step has a separate text file. Evidence · series_test, long_world
- [x] Rehearse a route through a proposed game · CP06 · 2026-12-19  Use ordinary actions and expected outcomes. Inspect the first failing step and its scene. The two saved routes cover 729 and 728 steps. Logical rehearsals assume free movement inside a scene. Evidence · rehearsal_test, decisions_test, production_review
- [x] Save continuity and dependency checks with a game · CP06 · 2026-12-19  Use the same checks in Studio, the command line and automated builds. A test fails when the author’s stated expectation fails. A continuity report alone never rejects a proposal. Evidence · game_checks_test, decisions_test, production_review
- [x] Replay old saves across a large revision · CP06 · 2026-12-19  Compared eight routes in two editions, covering six different choice patterns. All 32 saves required an explicit migration and then resumed correctly. The standalone player walked six scenes across three segments. Evidence · long_play, long_walk

**Qualification pending**  Independent review of long-range narrative or simulation consequences after revisions. The Rain Organ primarily exercises a chain of rooms with recurring branches.

**Next**  Have independent creators edit a project with several intersecting storylines or simulations. Review the lasting consequences without relying only on the expected outcomes written by the test author.

**Closure test**  Author and revise hundreds of interdependent scenes or storylines. Replay representative branches and old saves. Check persistent consequences, exceptions, inaccessible content and unrelated changes.

**Evidence**  `campaign_test`, `lore_test`, `plan_long`, `plan_play_test`, `long_world`, `long_play`, `long_walk`, `production_review`, `decisions_test`, `continuity_studio_test`, `impact_test`, `continuity_studio`, `continuity_audit_test`, `series_test`, `rehearsal_test`, `game_checks_test`

### G16 · Engine extensibility — Partial 

New reusable components run generated GDScript functions and spatial shaders. English, local models and external replies feed the same preview. Two original games exercise new rules with the RPG modules off.

- [x] Generate executable GDScript from a component definition · CP07 · 2026-12-19  Compile new numeric behavior with per-object state, shared flags and parallel assignments. The compiler accepts numeric expressions and emits native functions. Raw model source is never loaded as a script. Evidence · component_formula_test, components_test
- [x] Generate real spatial shaders · CP07 · 2026-12-19  Combine animated color, emission, surface properties and vertical displacement. All 2,940 sampled pixels on an adjacent object retained their color. Displacement changes the visible mesh only. Evidence · component_shader_test, component_gallery
- [x] Describe, attach and tune in English · CP07 · 2026-12-19  Define new rules and give copies independent parameters. Reuse them across numbered or named series. Add explicit expectations when a detail matters. Evidence · component_english_test, component_orrery, component_garden
- [x] Propose new behavior with a local or external model · CP07 · 2026-12-19  Preview a generated design, repair an invalid response and scope changes to the selected copy or the shared definition. The six live requests are reported separately. Only two matched their precise behavioral targets. Evidence · component_model_test, component_delivery
- [x] Try changes in the Component lab · CP07 · 2026-12-19  Exercise the actual rules, inspect source and checks, and test a new design on its own copy. A broken response preserved the previous definition. Undo and redo survived a later re-open in the recorded study. Evidence · component_studio_test, component_lab
- [x] Run and save interactive objects in a game · CP07 · 2026-12-19  Advance time in 50 ms steps, send interaction events and connect effects to player speed, health and shared flags. Checked quicksave, reload, page changes and compatible migrations. Evidence · component_runtime_test, component_orrery, component_garden
- [x] Test paths through a custom mechanic · CP07 · 2026-12-19  Trace a rule to its downstream gate, advance component time and assert a stored number. Nine English rehearsals checked different charge strengths and intervals, including slow and fast solutions. Evidence · components_test, component_dials
- [x] Validate local edits and shared revisions at scale · CP07 · 2026-12-19  Replayed the actual accepted counter from each small model across 256 instances. In each study an edit affected one copy, then a shared edit affected the other 255. A failed test left the saved file untouched. Evidence · component_delivery
- [x] Take a component into an independent Godot project · CP07 · 2026-12-19  Export ordinary Node scripts, spatial shaders and reusable JSON. The generated node and the game agreed on every step of a mixed input sequence. Host projects provide their own movement, time and saves. Evidence · components_test, component_delivery
- [ ] Extend custom components beyond prop interactions and fixed updates to other events, scene objects and physics.

**Qualification pending**  New behaviors are limited to the available inputs and outputs. Arbitrary Godot APIs and arbitrary source execution remain outside this implementation. Evaluate unfamiliar requests and independent games with their creators.

**Next**  Add authored inputs for contact, movement and actor or scene events, with previews and tests for their side effects.

**Closure test**  Independently author, verify, save and ship unfamiliar gameplay across several game types, including event and scene interactions beyond the current component interface.

**Evidence**  `component_formula_test`, `components_test`, `component_shader_test`, `component_gallery`, `component_english_test`, `component_orrery`, `component_garden`, `component_model_test`, `component_delivery`, `component_studio_test`, `component_lab`, `component_runtime_test`, `component_dials`

### G17 · Public release — Partial 

The MIT source is public at https://github.com/alutterb/grove. CP10 verified a Linux installation and standalone launch. Signed downloads, published release checksums, private reporting and the moderated update cycle remain open.

- [x] Install Studio without a separate Godot download · CP10 · 2026-12-19  Self-contained platform packages. The Linux pilot used a Unicode profile, preserved existing data, detected tampering and ran an exported player. Other operating systems still need launch tests. Evidence · linux_install_pilot
- [x] Go from an empty sky to a first playable goal · CP10 · 2026-12-19  Preview an optional Firefly Grove lesson, change an object and play. The guide keeps the example separate from saved work until you apply it. Evidence · welcome_test, creator_interface
- [x] Share a game that opens without the editor · CP10 · 2026-12-19  The desktop command combines the game and matching player with notices. Linux accepted keyboard input, saving and pause. Windows and both Mac layouts passed structural inspection. Evidence · standalone_test, desktop_export
- [x] Prepare redistribution and credits · CP10 · 2026-12-19  Grove and its runtime use MIT. A creator keeps rights to original game content. Exported builds carry notices. Third-party assets need their own permissions. Evidence · release_materials, standalone_test
- [x] Prepare feedback and contribution channels · CP10 · 2026-12-19  The editor prepares a local report for review. The source includes issue forms, support instructions, contributor guidance and a private disclosure policy. Publication and moderation are pending. Evidence · creator_setup_test, release_materials
- [ ] Run clean installs, reopen, upgrade, export and play on Windows x64 and both Apple silicon and Intel Macs.
- [ ] Verify live ChatGPT consent, an account model, a proposed edit, model limit handling and disconnection with a willing tester.
- [ ] Observe independent creators making and exporting three kinds of game. Record the first-play time, aim for under ten minutes and reproduce blockers.
- [ ] Sign distribution builds and complete macOS notarization. Verify the downloaded packages on clean operating systems.
- [ ] Publish the reviewed source, release checksums, support and private reporting channels. Complete a moderated issue and update cycle.

**Qualification pending**  A public release still needs signed downloads, account and device trials and a staffed support path.

**Next**  Verify private reporting and release checksums. Run native desktop trials, sign distribution builds and collect feedback from independent creators.

**Closure test**  On clean supported desktops, independent creators install Grove, create a game, reopen it, recover an edit and share a working export. Verify live plan access, downloads and support.

**Evidence**  `linux_install_pilot`, `welcome_test`, `creator_interface`, `standalone_test`, `desktop_export`, `release_materials`, `creator_setup_test`

## Updating this ledger

Keep verified entries and their dates. Record the test group, checkpoint and date for each newly verified outcome. Move a remaining item only after a passing check. Set a whole system to Closed with closed_on and closure_evidence only after its closure test passes. Reopen it if a regression invalidates that evidence. See [checks.json](checks.json) for the last verification snapshot and [Testing](TESTING.md) for current test groups.
