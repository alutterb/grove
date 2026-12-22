# Carrying playthroughs across edits

A save belongs to the exact world in which the player made it. When you approve a migration, Grove records how to convert that world's saves into the revised world. This applies equally to a puzzle with two switches and to a game with equipment, factions and dialogue.

An edit limited to [world page settings](WORLD_PARTITIONING.md) and [texture streaming settings](TEXTURE_STREAMING.md) keeps the same save identity. No migration is needed. Editing an object's recipe or event logic is a separate change and follows the review process below.

See [terrain and building migrations](SITE_MIGRATION.md) before moving walls or reshaping a hill. A saved position must have a compatible floor and an open path.

## Verify a revision

1. Play your world and save halfway through an objective with **F5**. Back up the original world and save before testing a release.
2. Change a description, adjust a surface or add scenery. Review the diff and choose **Keep compatible saves** before applying the change.
3. Start the revised game and press **F9**. Verify your current location, progress and available actions. Complete the objective and check that completed actions cannot pay twice.
4. Save again when satisfied. Loading performs the conversion in memory. The next save writes the new revision and keeps the previous valid slot as its backup. A later save can replace this backup.

Leave compatibility off for a new game, an unrelated import or a change that would invalidate player progress. A mismatched save is refused. The current play session stays intact. To recover, restore the world the save came from, then review the intended changes again.

## What carries forward

| Change | Behavior |
| --- | --- |
| Change text, appearance, presentation, positions or labels | Keep stored player state. Recheck that the old coordinates remain safe. |
| Add a faction or enemy | Start its reputation at zero or its health at the authored maximum. Previously injured enemies keep their absolute health. |
| Add an objective to an older world | Initialize an empty progress counter. Completed past events are never automatically replayed. |
| Enable simulation in an existing world | Start the clock and place actors using the approved revision's start time and spawn points. Preserve player state. |
| Add a simulated actor | Place just that actor at its authored location. Existing actors retain their saved positions. |
| Edit a schedule, reaction, movement speed or start time | Resume the existing clock and actor positions. Apply the new rules when play resumes. A new game uses the revised start time. |
| Remove simulation or a tracked actor, shrink the playable bounds, or invalidate a possible patrol index | Refuse the migration. Use an explicit ID remap for a renamed actor. |
| Edit faction links or hourly changes | Keep saved reputation. The new rules affect future events and hour boundaries. |
| Rename a persistent record | Supply an explicit one-to-one ID remap. The old ID must disappear and the new ID must be unused in the old world. |
| Change a goal's event sequence or target, remove a saved quest stage, or change which stages are terminal | Refuse the migration. A target rename with an explicit matching remap is supported. |
| Rename or remove something a game script moved, hid, recolored or copied | The script's changes follow the new ID. Those to a removed object go with it. |
| Add or remove a [game script](SCRIPTS.md), or change its variable names | Refuse the migration. Editing a script's code keeps its saved variables. |
| Remove a persistent record, change item kind, replace a collected pickup's item, or lower enemy health capacity | Refuse the migration to avoid losing progress or creating invalid values. |

A goal's progress is a count of completed steps. Reordering those steps would silently change what the player had already done. Add a separate goal for new actions. Make sure any added goal can still be completed if a returning player already took a one-time pickup or defeated an enemy.

## Carrying the new rule state forward

- A deadline records its phase and remaining seconds. A saved actor records trust, recent events and the active goal. Preserve the IDs and definitions of timed goals and actors with memories when carrying saves across edits. A compatible zone remap translates historical event locations.
- Keep the same exchange currency, starting balances, offer keys, initial stock and station IDs. You may change prices, but removing buyback, lowering a cap, introducing a tighter cap, or adding or removing the entire exchange requires a fresh run.
- A diplomatic pact publishes flags derived from current standings and a possible ceasefire. Preserve the pact configuration, faction IDs and faction simulation switch. A loader rejects inconsistent derived flags.
- Review each proposed carry-over before saving. A compatible cosmetic revision of Prism Garden preserves a live countdown, the accepted currency, the crafted item and the observation. Changing the countdown duration instead requires starting a new run.

## Saving a moving world

Simulation is optional. Worlds without it keep the original version 1 save format. Enabling simulation adds a clock and actor records to that same envelope. Approve the change with **Keep compatible saves** so Grove can initialize the missing records in older slots.

Grove saves absolute game minutes, including fractional minutes and elapsed days. Every simulated actor retains its current zone, X and Z coordinates, activity, whether it was reacting to a flag, patrol index, remaining pause and up to ten seconds of pending movement. This includes actors outside loaded cells. Routes and loaded models are rebuilt on resume. Changing a schedule or reaction can immediately change an actor's activity. Check that revised obstacles and portals still allow travel from saved positions.

For a quick check, save with a moving actor in a different zone from its starting point. Rename that zone, add another actor and approve the remap. Load the old slot. The first actor should resume from the renamed zone, the new actor should start at its authored location and the clock should continue from the saved time.

If faction simulation is enabled, a direct change of +5 with a +50% link awards +3 to the linked faction. A −50% link deducts 3. Grove rounds each contribution to the nearest integer, with halves away from zero. Direct and incoming changes combine once per event. Links never propagate a second time. Hourly changes follow the same rule for each elapsed hour. Loading a slot does not repeat a reward or advance the clock for time outside the game.

## Command line

For an ordinary compatible edit, add `--keep-saves yes` to your preview and apply commands. For ID changes, put the reviewed mappings in a JSON file and use `--keep-saves /path/to/remaps.json` on both commands. If the mapping changes, preview the revision again.

## Stable IDs for authors and tools

Keep the same ID for a display-name change. For a true ID change, update all references in the proposed world first. Supply the mapping from each old ID to its replacement as a separate, reviewed input. The key is the table name.

```json
{
  "zones": {"hall": "atrium"},
  "actors": {"guide": "curator"},
  "props": {"case": "cache"},
  "items": {"blade": "sword"},
  "goals": {"route": "path"}
}
```

The other supported tables are `enemies`, `factions`, `quests` and `dialogue`. Flags and IDs of individual quest stages must remain stable. A rename applies wherever that ID appears in the saved state, including simulated actors and their current zones, equipped items, taken pickups, defeated enemies and the active conversation.

For custom authoring tools, validate both worlds with `Graph.errors` first. Use the editor's normal revision guard for the final write. This GDScript example returns the proposed world without writing anything.

```gdscript
const Migration = preload("res://runtime/migration.gd")
const Store = preload("res://addons/grove/workspace.gd")

func carry_saves(before: Dictionary, after: Dictionary, renames: Dictionary) -> Dictionary:
    var prepared = Migration.prepare(before, after, renames)
    if prepared.has("error"):
        return prepared
    return Store.verify(prepared.world)
```

## Limits and verification

- Up to 32 consecutive approved edits can be linked. Skipping an approval breaks the chain. Approving the next revision starts from that exact parent. Archive the project and save history before intentionally starting a new lineage. There is no automatic downgrade.
- Editor saves and game packs use separate fingerprints. The pack removes private voice and theme notes. A pack's save folder also depends on its title, so keep the title stable across releases using the same save directory.
- The loader verifies the payload checksum, requires a matching chain endpoint, rejects collisions and validates the final state before installing it. These checks detect accidental corruption. They do not authenticate user-edited files.
- The slot limit is 16 MiB. The clock stops advancing at one billion game minutes. Reputation stays within ±1 billion. Exceeding the limit in an explicit effect rejects the entire event, including related rewards. Hourly changes stop at the limit.
- Approval checks structural compatibility. Inspect edited collision geometry, key items, one-time events, requirements and story meaning in play. The converter cannot establish that every existing player can still finish a changed campaign.

Run `godot --headless --script tests/migration_test.gd` from the project folder. The test uses disposable save files, both fingerprint variants, remapped IDs, a legacy save, multiple approved revisions, failed conversions and backup recovery.

Run `godot --headless --script tests/memory_test.gd` to check simulation upgrades from older worlds, actor and zone remaps, inactive actors, malformed snapshots, and optional faction effects.
