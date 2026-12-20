# World facts and continuity

A fact records a subject, a field, a value and the text that supports it. Give it a branch and a date range to distinguish alternate stories from contradictions. Only the fields you explicitly bind can receive proposed changes.

## Make a clue that survives revisions

Start in an empty sky. In **English** or **Brief**, paste these lines, keeping the line breaks. Preview and apply. The example uses no combat, progression or inventory.

```text
Add an actor named Ada at (2, 2)
Add a sign named Ledger at (-5, 0)
Set the text of Ledger to "Ada grew up in Eastport."
Add a sign named Marker at (-2, 3)
Add a sign named Rumor at (4, 3)
Add a line named Greeting for Ada: "Hello."
Record fact birth: Ada's home is "Eastport" from props.ledger.text on branch dawn from day 1 to day 20
Also find fact birth by "amber coast"
Use fact birth in dialogue.greeting.text as "I grew up in {value}."
Use fact birth in props.marker.text as "Road to {value}."
Use fact birth in props.rumor.text as "She is from {value}."
Protect props.rumor.text for fact birth because "An intentionally misleading clue."
Set the text of Rumor to "I saw her arrive from the moon."
```

Change the source sign in English with `Set the text of Ledger to "Ada grew up in Westport."`. Check the warning before applying. The source fingerprint has changed, so a repair requires an explicit review. After confirming the new wording, propose the following batch.

```text
Change fact birth to "Westport"
Confirm source for fact birth
Repair fact birth
```

Inspect the changed sign and greeting. Both should now mention Westport. The false clue stays untouched. An independent hand edit to an unprotected field stops repair. Use `Refresh props.marker.text for fact birth` to deliberately replace that edit, or protect the field and repair the other uses.

## Keep alternatives separate

Try `Record fact alternate: Ada's home is "Tarn" from zones.main.name on branch frost from day 1 to day 20`. Its field and dates match the first account, but the two branches are independent. Moving it to `dawn` with `Set the branch of fact alternate to dawn` produces a contradiction. Resolve the discrepancy by correcting the value, changing the date range, restoring the separate branch or recording a reason for an intentional difference. The example uses the zone name as an available source field. In your own world, cite a record that actually supports the assertion.

| Instruction | Effect |
| --- | --- |
| `Record fact first: Main's landmark is "Lighthouse" from zones.main.name` | Omitted branch and dates default to `shared` and days 0–999999. |
| `Date fact alternate from day 21 to day 40` | Both endpoints count. Days 20 and 21 are adjacent. |
| `Set the branch of fact alternate to frost` | Distinct branch IDs are independent. A `shared` fact applies to every branch. |
| `Mark fact alternate as an exception because "An unreliable narrator."` | Exclude this assertion from contradiction checks while retaining it in search. |
| `Clear the exception for fact alternate` | Restore contradiction checks. |
| `Set the field of fact alternate to "destination"` | Change which attribute is compared. |
| `Set the subject of fact alternate to Main` | Reassign the fact using a name or stable record reference. |
| `Set the source of fact alternate to props.ledger.text` | Cite and fingerprint a different source. |
| `Remove alias "amber coast" from fact birth` | Remove one explicit search term. |
| `Unprotect props.rumor.text for fact birth` | Make the field eligible for revision. A prior hand edit still requires an explicit refresh. |
| `Unlink props.rumor.text from fact birth` | Remove the binding and retain its current text. |
| `Remove fact alternate` | Remove the assertion and its bindings. Existing rendered text stays in the game. |
| `Clear lore` | Remove all fact metadata and bindings without changing authored text. |

## Supported references and safeguards

- Use up to 30,000 stable fact IDs within the 16 MiB single-file limit or the [partitioned revision budget](PARTITION_STORE.md). Fact and branch IDs start with a lowercase letter and contain up to 48 lowercase letters, digits or underscores. Field names support 80 characters, values 320, aliases 100 and exception reasons 240.
- Subjects are records from any standard world table. Supported text paths are `actors.ID.role`, `props.ID.text`, `dialogue.ID.text` and `zones.ID.description`, `items.ID.description` or `quests.ID.description`. Sources may also cite the name of a record with a name. The source field must contain text.
- Each fact supports 16 aliases and 32 dependent fields. A template has exactly one `{value}` and at most 1,000 characters. One field can have only one owner. Use distinct lines for different branches. Adding or changing a binding explicitly writes its proposed text. The project review shows all edits.
- Missing referenced records fail validation. A source fingerprint covers the record path and text. The compiler can detect a revision but cannot prove the source is truthful. The confirmation command acknowledges the new wording. It does not infer the new fact value.
- Two active assertions conflict when their subject and normalized field match, their dates overlap, their branches are compatible and their normalized values differ. Comparison ignores letter case and repeated spaces. The sweep reports a conflicting witness per new interval, capped at 100 diagnostics. Separate words such as “birthplace” and “home” remain distinct fields.
- Repairs follow one layer of declared text bindings. If a changed line supports another assertion, review its new source before repairing that assertion. Runtime choices and clocks need separate gameplay rules. Changing a branch label alone does not change the scene a player sees. Review translations and rebuild any recorded lines affected by changed dialogue.

## Search, model context and evidence

In the Grove editor, submit `Find facts about amber on branch dawn on day 7` in **English** or **Brief**. Use `Show world facts` for the timeline. The panel displays up to 32 matches and links to the source and affected records. Fact lookup opens the inspector without proposing edits.

Use a fact ID, subject name, value or alias. The offline index ranks matching words by how rare they are and assigns lower weight to related English terms using [the local semantic index](SEMANTIC.md). A query for “mend” can retrieve “repair”. For specialized terminology, record aliases. The index does not read arbitrary prose for implied relationships. Model context includes relevant facts with branches, date ranges, source paths, exceptions and stale flags. Selected records receive priority.

`Lore.search(world, query, limit, branch, day)` supports an empty query for a timeline and `-1` for all days. For repeated retrieval, call `rebuild(world)` on a `Lore.new()` index and reuse `find(query, limit, branch, day)` until the world changes. Empty branch searches every branch. Named branches include shared records. Results are limited to 100 per call. Each includes a match explanation and a stale-source indicator. Pass `false` as the final optional semantic argument of `Lore.search` or `find` to compare with lexical retrieval. `Lore.impact(before, after)` summarizes changes and protected targets in the proposed revision.

Run `python3 tools/verify.py --only lore_test`. The test seeds over 10,000 facts, retrieves a concept match, plants contradictory data and stale text, and repairs only the affected fields. Index build and lookup timings reflect this synthetic fixture. They do not measure general language understanding or long-session play.
