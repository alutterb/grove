# The Rain Organ · Carry decisions across revisions

A keeper in the first room asks you to play a low or high note. In room 240, play low regardless of your first choice. With an opening low note, the west gate leads to rain. An opening high note sends you east to glass. Walking back and changing that first decision changes the ending without erasing the other notes.

The names and expected outcomes belong to this optional test game. The probe calls the same player state, dialogue, save and migration code as other Grove projects. The engine has no rule for how many rooms a game should contain or which choice should win.

## Reproduce the tests

Use Godot 4.8 from the project directory. This example uses a fresh temporary directory in a POSIX shell. The [world construction test](LONG_WORLD.md) generates its two snapshots there. If you have both snapshots already, copy them into an empty directory as `Before.json` and `After.json` and skip the first Godot command.

```sh
trial="$(mktemp -d)"
godot --headless --fixed-fps 60 --script docs/measurements/long_world.gd -- "$trial"
godot --headless --fixed-fps 60 --script docs/measurements/long_play.gd -- "$trial" --build
godot --headless --fixed-fps 60 --main-pack "$trial/Rain-Organ.pck" \
  --script "$PWD/docs/measurements/long_walk.gd" -- "$trial"
```

Omit `--build` to repeat only the logical test. It reads both worlds and removes its own temporary save slots. With `--build`, it also creates a standalone game and two old test saves in the trial folder. It refuses existing output names. The slot envelopes contain the time of creation, so exact file hashes can differ between runs. The report identifies the files it used.

To try the revised game yourself, run `godot --main-pack "$trial/Rain-Organ.pck"`. Walk with **WASD**, approach the opening portal and press **E**. Face a keeper, press **E**, then choose **1** for low or **2** for high. Step around the keeper and look for the blue lamp at the next gate. The return portal is beside the gold lamp. At the fork, face the intended doorway. The two test saves are independent of personal quicksaves. The physical test reads them by explicit path.

## Logical replay

[long_play.gd](measurements/long_play.gd) starts the original and revised games with each of six input patterns. It uses `talk_to`, `choose`, `interact` and `Locales.resolve`. It reads live requirements and responses without assigning flags or locations. For the stripped runtime copy it repeats the all-low and all-high patterns. The original and revised runs together make 16 complete traversals.

| High notes chosen | Alternate dialogue lines per traversal | Final region |
| --- | ---: | --- |
| None | 0 | Rain |
| Every note | 239 | Glass |
| Odd positions | 120 | Glass |
| Even positions | 119 | Rain |
| First only | 2 | Glass |
| All except the first | 237 | Rain |

The last two patterns separate the first decision from every later one. An independently computed expected choice sequence checks the resulting flags at the end of each route. The test checks gates before and after choosing a note, tests both responses of signs that depend on a decision nine rooms earlier and examines the coda after each arrival. Across the full routes, visits to ending return gates and the backtracking test, the run reached 243 zones, used all 484 portal IDs and displayed all 240 main lines and 239 conditional variants.

## Old saves

The test creates four save files per pattern and world type. Three are mid-conversation. One is after the ending.

| Saved at | Recorded flags | Expected restoration |
| --- | ---: | --- |
| Reed 2 | 2 | Return to the second keeper's open conversation |
| Reed 120 | 238 | Resume with the first 119 choices intact |
| Reed 240 | 478 | Resolve the final response using the first note |
| Ending | 480 | Preserve the destination and all 240 decisions |

Each of the 32 files is read back on its original revision. Loading the file on the unapproved revision must fail and leave the live state unchanged. The test then uses `Migration.prepare` for one direct approval from the first snapshot to the final snapshot. It verifies both the editor and exported-game identities, reopens each old slot, continues it to completion and compares all final state with a clean playthrough of the revised world. Resaving must preserve the original slot as a byte-identical backup.

In a separate reversal, the test resumes the all-low save at reed 240, returns through all 240 back portals, changes the first note to high and verifies that the other 477 recorded flags survive. It advances through the unlocked rooms, checks the revised last response, chooses low again and reaches glass.

## Checks that must catch a problem

- **Unexpected lock.** In a private copy, the gate from reed 239 to reed 240 also requires a high first note. The graph still passes structural validation. The all-low route stops at the new lock while the corresponding high-first route can cross. This is a branch-specific failure. Backtracking can still change the first note.
- **A protected field changes.** The authored revision updates 24 motif names and 48 bound fields while leaving 24 first-edition rumors intact. The test adds a stray edit to one protected rumor in a private copy. Ordinary fact checks deliberately ignore that field. Comparing the text with the first revision catches the change.

## Physical replay

[long_walk.gd](measurements/long_walk.gd) runs against the standalone pack. It uses keyboard events to move the normal player, interact and choose. It opens the first two rooms from the starting zone. It then uses the game's quickload routine with each old test save to resume in the final room. It chooses the same low note both times, walks to the appropriate gate and inspects each destination sign. Both old files must remain byte-identical.

The recorded traversal covers six zones and 35.10 meters on foot. Distance excludes portal travel and loading. The four-page cache peaked at four pages and evicted 17 during the run. These are payload pages, not a measure of total process memory.

`LONG_PLAY` and `LONG_WALK` are JSON records printed by the probes. Each must report `passed` as true. Logical coverage samples decision combinations. It does not enumerate every combination, simulate movement in every room, or rate the writing. The revised pack is tested against one earlier snapshot. Long migration chains, independent content review and performance on target devices need separate evidence.
