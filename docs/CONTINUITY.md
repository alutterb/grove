# Keep a game coherent across many edits

An object can carry part of the design even when no one remembers the original request. Here is one way to make that visible. Say why the object matters, inspect what else uses it and save a path the player must still be able to take.

The tools work independently. A design note is guidance. A dependency shows a possible effect. A rehearsal actually tries a sequence of actions against game state. A saved check specifies a condition the author wants to keep testing.

## Start with the optional study

Open a separate copy of Grove in Godot 4.8. Use **English** in the full editor. Preview `Open the Rain Organ example.` and apply the proposal. The sample replaces the active world on acceptance. Keep your own project and its saved checks separate. Ordinary projects still start with empty sky.

The example uses a submerged city as a musical instrument. Either gate at the end requires the player to have finished the performance. Which gate opens depends on the first choice. These are rules of this example, authored using ordinary records. Neither the room count nor the genre is a requirement for Grove.

1. Preview and apply the following decision. It gives the model the reason for a relationship that appears in several records.

```text
Remember decision first_note about dialogue.note1, props.raingate, props.glassgate: "Only the first note decides which city wakes."
```

2. Ask each question separately. Read-only requests open **Project → Continuity**. The first shows the author’s note. The second follows the actual flag to both gates, even if you never added the note.

```text
Recall project memory about dialogue.note1.
Trace impact of flags.high1.
Review continuity.
```

3. Under **Project → Game checks**, paste the [eight example checks](../examples/production/rain_organ.checks.txt). Run them and choose **Save checks** if you want to keep them with this copy. They include a 729-step route to Glass and a 728-step route to Rain. The sample world and the check list are separate files.
4. Preview `Require played121 is true for props.onward120.` In the change list choose **Review pending impact**. In the panel ask `Review continuity.` The edit is legal, but to enter room 121 the player would already have to have played there. Look for `props.onward120`. The first 120 chambers and Main remain reachable. Both final cities and the next 120 chambers are cut off.
5. Return to the proposal and discard it, or apply in this test copy to observe the regression. **Run game checks** should now show five passes and three failures. Both rehearsals stop at step 361 in room 120.
6. To repair the applied edit, preview and apply `Require played120 is true for props.onward120.` Repeat the checks. Both routes should finish again.

See [the recorded editor walkthrough](CONTINUITY_STUDIO.md) for a small example with a deliberate contradiction. The [interactive study](Grove-Progress.html#production) contains all 53 edit requests, two versions of every motif and the recorded outcomes. For the standalone game, run `godot --main-pack docs/measurements/06-production/Rain-Organ.pck` from the Grove directory.

## Project memory

Add or revise decisions in **English** or **Brief** in the full project. Use short, stable identifiers. A decision about the project as a whole needs no watch list.

```text
Remember decision tone: "Let quiet spaces tell the story."
Revise decision tone: "Let quiet spaces tell the story. Leave room for surprises."
Recall project memory.
Forget decision tone.
```

Each request above stands alone. A watch list stores a fingerprint of each whole record. Changes to a position count just as changes to dialogue do. A deleted record leaves a visible missing link. This is useful when reviewing a proposal. It never prevents a record from being edited or removed.

| Purpose | Separate request |
| --- | --- |
| List relevant decisions for the selected object | `Recall project memory about it.` |
| Find a word in the saved notes | `Recall project memory about city.` |
| Update the wording without approving changed records | `Revise decision first_note: "Return visits may change the first note."` |
| Replace the watched records and capture their current versions | `Watch decision first_note about dialogue.note1, props.glassgate.` |
| Accept the current versions after checking the links | `Confirm decision first_note.` |
| Change a record-specific decision into general guidance | `Watch decision first_note about project.` |
| Remove the decision | `Forget decision first_note.` |

If a watched record is missing, update the watch list or restore that record before confirming. Taking back the exact change clears a stale comparison. Replacing the list explicitly refreshes all its references.

The editor stores decisions in the world’s optional `memory` field. They survive save, reopen and undo. They are absent from playable packs and player compatibility fingerprints. Keep confidential information out of notes. They travel with editable project files. General game builds and edits send every decision to the configured model while the project fits in about 200,000 characters. In a larger project they send relevant excerpts. Specialist requests also start with relevant excerpts. During any connected build or edit, except component and team planning requests, the model can search the decisions and read any of them in full, so treat every decision as something the configured model may see.

A model request ranks decisions by the selected record, its scene, explicit record names and words in the request. Project-wide notes receive a smaller baseline weight. Up to 24 notes fit within 8,000 characters of serialized reference data. Each excerpt includes up to 1,000 characters of text, its status and up to 16 references. The request states how many decisions were left out, and a connected model can use `find` and `read` to look them up. A request copied for an external model cannot look anything up, so it only states what was left out. A project can store up to 65,536 decisions, each up to 16,000 characters and 256 watched records. The current request takes priority. Retrieval does not guarantee the model will interpret a note as intended.

## Choose the right check

| Question | Tool and scope |
| --- | --- |
| What might use this value? | [Trace dependencies](IMPACT.md). Check the reason and route for each link. Some represent alternatives. |
| What links would change if I applied this proposal? | [Review pending impact](CONTINUITY_STUDIO.md). Compare the saved and proposed records before accepting. |
| What looks unreachable or stale? | [Continuity review](CONTINUITY_AUDIT.md). This optimistic search can miss incompatible requirements. |
| Can a particular action sequence work? | [Rehearsals](REHEARSAL.md). They execute game logic with free movement inside each scene and no elapsed time. |
| Can a player physically walk through the doorway? | Play the level or run a movement test. The [recorded example](LONG_PLAY.md) walks six scenes and loads two migrated saves. |
| How do I apply a repeated change? | [Numbered and named series](SERIES.md). These expand to ordinary edits before the proposal is committed. |

Use the word `Rehearse` to start a single route in Studio. In a saved [Game Checks](GAME_CHECKS.md) list, close each route with `End rehearsal.` so other checks can follow it. A short example for The Rain Organ follows.

```text
Expect no continuity findings.
Expect a link from flags.high1 to props.glassgate within 1 step.
Rehearse Opening.
Use props.begin.
Talk to actors.keeper1.
Choose "Play the high note."
Expect flag high1 is true.
Use props.onward1.
Expect zone zones.reed2.
End rehearsal.
```

A review alone is advisory. Adding an expectation makes it part of your chosen [automated checks](CI.md). For a game containing intentional dead ends, use specific routes and link checks instead of requiring a completely clean review.

## Command line and reproduction

From the project folder, these examples assume The Rain Organ is already the active world. They are read-only. Use a plain text file containing just one rehearsal, without the Game Checks closing line, for `--input`. A failed rehearsal returns exit code 1. Inspect the response to distinguish an invalid request from a playable route that diverged.

```sh
godot --headless --script tools/direct.gd -- --text "Trace impact of flags.high1."
godot --headless --script tools/direct.gd -- --text "Require played121 is true for props.onward120." --impact "Review pending impact."
godot --headless --script tools/direct.gd -- --text "Require played121 is true for props.onward120." --impact "Review continuity."
godot --headless --script tools/direct.gd -- --input opening.txt
```

The following commands use private fixtures and can run with the normal blank project.

```sh
godot --headless --script tests/decisions_test.gd
godot --headless --script tests/continuity_studio_test.gd
godot --headless --script docs/measurements/production_review.gd
```

See [world construction](LONG_WORLD.md) and [branch and migration tests](LONG_PLAY.md) for reproduction of the 53 authored changes, 16 logical playthroughs and the keyboard replay. This study establishes repeatability on a large, regular structure. It does not measure novel writing, highly interconnected simulations, target GPU performance or the quality of a full commercial game.
