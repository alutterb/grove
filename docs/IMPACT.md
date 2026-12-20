# Trace the consequences of a change

Use a trace when you want to know what else to look at before accepting a change. The trace only reads the project. It can show that a dialogue choice controls a distant door even when the two records share no words.

## A clue, an unreliable witness and a locked gate

In an empty project, preview and apply the following lines together in **English**.

```text
Disable combat, inventory, journal and progression.
Add a scene called Gallery.
Add a portal named Lift in Main at (1, 2) to Gallery at (0, 5).
Add an actor named Ada in Main at (2, 2).
Add a sign named Ledger in Main at (-5, 0).
Set the text of Ledger to "Ada came from Eastport."
Add a sign named Marker in Gallery at (-2, 3).
Add a sign named Rumor in Gallery at (4, 3).
Add a line named Greeting for Ada: "Hello."
Add a choice "Remember this place." to Greeting then set remembered true.
Require remembered is true for Lift.
Record fact birth: Ada's home is "Eastport" from props.ledger.text on branch dawn from day 1 to day 20.
Use fact birth in dialogue.greeting.text as "I grew up in {value}."
Use fact birth in props.marker.text as "Road to {value}."
Use fact birth in props.rumor.text as "She is from {value}."
Protect props.rumor.text for fact birth because "Wrong by design."
Set the text of Rumor to "I saw her arrive from the moon."
```

Enter `Trace impact of props.ledger up to 5 steps.` as a separate request. The trace follows these links.

| Step | Record | Why inspect it |
| --- | --- | --- |
| 1 | `facts.birth` | The ledger supplies the source text. |
| 2 | `dialogue.greeting` | The line quotes the fact. |
| 2 | `props.marker` | A sign in the other scene uses the same fact. |
| 2 | `props.rumor` | The author protected this field to preserve a deliberate lie. |
| 3 | `flags.remembered` | A choice on the greeting sets this flag. |
| 4 | `props.lift` | The portal checks the flag before admitting the player. |

A trace includes other references too, such as the actor who opens the greeting. The printed words on a sign do not themselves unlock a door. A record-level trace offers a review list for the author. It does not infer causality from the meaning of prose.

Now preview `Set the text of Ledger to "Ada came from Westport."` Leave that change pending. Open **Pending impact** in **Continuity**, or enter `Review pending impact.` in the panel. The changed record is listed separately from the records it can affect. Inspect the source and the protected exception before deciding whether to apply the edit. See [world facts](LORE.md) for intentional repairs.

## Choose the scope

| Request | What to expect |
| --- | --- |
| `What depends on Ledger?` | Match a unique record name. If ambiguous, use the stable ID. |
| `Trace impact of it.` | Start from the current selection. |
| `Trace impact of facts.birth up to 2 steps.` | Show nearby linked records and consequences. |
| `Trace impact of flags.remembered with 20 results.` | Start at a shared condition and trace its consumers. |
| `Review pending impact up to 8 steps with 50 results.` | Compare the saved graph with the draft. Include lost and newly added connections. |

Use from 1 to 256 steps and 1 to 4,096 displayed rows. Defaults are five steps and 100 rows. Results are ordered by distance, then stable ID. Each record appears once, with a shortest witness. A record already listed as a direct edit stays in the changed set. Cycles in dialogue and shared signals are allowed. Use **Trace from here** to investigate farther downstream.

## How to read the evidence

Grove indexes record references once per snapshot. That includes positions in scenes, portal destinations, dialogue speakers and continuations, goal steps, timers, rig targets and [world rules](WORLD_RULES.md). Scene membership runs from the scene to its contents. Merely sharing a scene does not make every object a dependency of its neighbors. A gate does not pull its entire destination into a trace.

The index also links explicit flag writers and readers, including conditional variants, actor reactions, goal outcomes, conditional surface finishes, memories and diplomatic relationships. Quest-stage conditions use `stages.quest_id.stage_id`. Supplies can travel from pickups, enemy drops or recipe stations to inventory requirements. Project decisions watch referenced records through `memory.decision_id`, even when a watched record has been removed.

- Comparing a draft uses separate traversals of the original and revised graphs. A removed link cannot be joined to a new link to invent a route that never existed. The report favors the shorter path and prefers the revised path when distances match.
- A displayed path is one explanation. Other equal-length paths and alternate fields can exist. A result tagged as protected points out a deliberate exception on the displayed binding.
- A flag may be set to either value. A condition may never be met. The trace does not simulate time, item quantities, positions, mutual exclusion, reputation thresholds, collision or arbitrary prose. Use **Review continuity** and playtests for those follow-up questions.
- No project data, scene geometry or dialogue text is automatically changed by an impact query.

For a repeated analysis of one snapshot, call `Impact.new()` and `build(world)` once, then `follow(key, depth, limit)`. Rebuild after an edit. The result’s `total` counts linked records within the requested depth. `more_depth` reports links beyond it. `truncated` covers either that boundary or a row limit. The `route` array on each visible row preserves a concrete chain of IDs.

Run `godot --headless --script tests/impact_test.gd` from the project folder. The test covers this English example, deliberate exceptions, pre-edit and post-edit witnesses, 2,500 readers of one signal, quest-stage separation, conditional finishes, crafting and references to removed records.
