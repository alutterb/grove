# Revising a connected world in English

*The Rain Organ* is an optional test project for Grove. Each of 240 chambers is one reed of a submerged instrument. A keeper asks which note to play. A high note in the first chamber wakes the city of Glass. A low note wakes Rain. You can walk back and change your answer.

The game has no combat, inventory, journal or progression. Its music is described in text. It uses the same editor, records, flags and save system as other Grove projects. Opening the engine still gives you an empty sky.

For a quick preview, enter `Open the Rain Organ example.` in **English**. Review it in a separate project. See [the route and save tests](LONG_PLAY.md) for the playable build.

## Build the test world

In a new empty project, use **English** in the full editor. Paste the contents of each linked file as a separate request, preview the changes, then apply before moving to the next file. The order matters because some requests refer to scenes or characters added by an earlier one. The two shorter editing examples below assume this starting version.

| Step | English source | Result |
| --- | --- | --- |
| 1 | [Reeds](measurements/06-Reeds.txt) | Set the theme and spawn. Add the two endings and 240 chambers with keepers, scores, old printed editions and lamps. |
| 2 | [Channels](measurements/06-Channels.txt) | Connect the chambers in both directions. The forward gates depend on decisions made in the next step. |
| 3 | [Voices](measurements/06-Voices.txt) | Add 240 conversations and 480 choices. Each sets a local completion flag and the pitch selected for that chamber. |
| 4 | [Resonators](measurements/06-Resonators.txt) | Place instrument parts and label the signs in every chamber. |
| 5 | [Movements](measurements/06-Movements.txt) | Group the chambers into 24 movements. Give each a distinct motif, a regional decision, a source text and an intentionally protected copy. |

In Play, take **Begin** from the opening room. Talk to Keeper1, make a choice and use the gate by the blue lamp. The amber lamp marks the way back. A high note usually changes the next keeper’s greeting. The high note at the start of each ten-room movement also unlocks its last score. Keeper240 remembers the first pitch. The two exit gates require the last performance as well as the correct first pitch.

## Make one local change with distant consequences

In the first edition, the opening movement is called *Harbor Fog*. The text on Score1 is the source. The default greeting in chamber 2 and the description of chamber 10 use that fact. The old printed edition on Rumor1 has a protected binding. To rename the movement, preview this batch after reviewing the new source text.

```text
Set the text of props.score1 to "Movement 1 / Bell Buoy.".
Change fact phrase1 to "Bell Buoy".
Confirm source for fact phrase1.
Repair fact phrase1.
```

Score1, the fact, the greeting and the chamber description change. Rumor1 still reads “The first edition calls this Harbor Fog.” A conditional greeting can temporarily replace the default line in Play. The previous note and the updated fact serve different purposes.

A separate edit can restage a whole movement. This example uses an [English series](SERIES.md) to update ten chambers in one proposal.

```text
For each number from 131 to 140:
Set the style of zones.reed{n} to oasis.
Set the role of actors.keeper{n} to "Tuner {n} / register 14".
Color props.pipe{n} #3e84a7.
Rotate props.pipe{n} to 168 degrees.
Move props.droplet{n} to (-4, -2).
End repeat.
```

## What the test checked

The [rebuild script](measurements/long_world.gd) feeds the five requests and 48 further revisions through the ordinary English compiler. All edits start from an empty project in a separate folder. The two kinds of edit visit the 24 movements in different orders.

- **Inputs.** The 53 transactions expanded into 6,331 instructions and 6,643 operations. One instruction can change more than one record.
- **Persistence.** Every commit was opened independently from disk. The probe compared the complete saved world after normalizing JSON numeric representations. It also checked each approved revision against an independently constructed expected record set. It rewound and replayed all 24 retained undo slots, comparing the disk hash at each step.
- **Scope.** Of 3,370 scene, character, object and dialogue records, 894 changed and 2,476 were identical at both endpoints. The 24 facts are counted separately. A checksum over all 484 portals and 240 old-edition signs was checked after every revision. The 48 updated fields bound to motifs all matched the source and all 24 protected first editions retained their text.
- **Conflict handling.** A conflicting motif, a changed source fingerprint and a hand-edited dependent each produced a diagnostic. Repair was refused in all three cases. Marking the conflicting account as an intentional exception retained both accounts. Removing a required speaker, referencing a missing object in the last iteration of a series and committing a stale draft also failed without changing the saved world.
- **Inaccessible content.** A test-only proposal changed the forward gate in chamber 120 to require a decision in chamber 121. That decision could only be made on the far side of the gate. A separate check following this chain counted 122 inaccessible scenes. Restoring the local requirement reproduced the full accepted world.

| Record | Before and after | Changed by revisions |
| --- | ---: | ---: |
| Scenes | 243 | 186 |
| Keepers | 240 | 240 |
| Objects | 2,647 | 444 |
| Dialogue records | 240 | 24 |

Each batch is one reviewable transaction. A single long free-form model request was not tested. Most rooms share a template, and the choices reuse two actions. This workload measures repeated creation, directed changes and preserved dependencies. It cannot establish story quality or the performance of a densely rendered commercial game. Separate [runtime route](measurements/long_play.gd) and [player input](measurements/long_walk.gd) probes test gameplay and save continuity.

## Reproduce the run

From the project folder, use a new empty output directory outside the project. In a POSIX shell with Godot 4.8 on the path, run the following commands.

```sh
out="$(mktemp -d)"
godot --headless --fixed-fps 60 --script docs/measurements/long_world.gd -- "$out"
godot --headless --fixed-fps 60 --script docs/measurements/long_play.gd -- "$out"
```

The first command creates `Before.json`, `After.json` and a `steps` directory containing every accepted English request in order. `Work.json` is the scratch world. The final `LONG_WORLD` line includes record counts, per-step source hashes, acceptance hashes and observed errors. The second command reads those snapshots for its runtime tests. Keep both snapshots if you plan to repeat the old-save checks.
