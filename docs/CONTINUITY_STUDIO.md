# Review a change before saving it

Choose **Project → Continuity** in the full Studio editor, or preview `Review continuity.` in **English** or **Brief**. The panel is read-only. **SAVED** means you are inspecting the last accepted project. After previewing an edit, use **Review pending impact** in the change list to inspect the **PREVIEW**. Press **Esc** to return with the proposal intact.

| What you want to know | Ask in the panel |
| --- | --- |
| Which records depend on this selection? | `Trace impact of it.` |
| What did we decide about the ledger? | `Recall project memory about props.ledger.` |
| Which connections might this proposal affect? | `Review pending impact.` |
| Which decisions and consistency issues need attention? | `Review continuity.` |
| How far does this shared flag reach? | `Trace impact of flags.sailing up to 8 steps with 200 results.` |

Choose a row for the reason, scene, excerpt and available links. **Trace selection** starts from the scene selection. **Trace from here** starts from the highlighted result. Select a linked record or a watched record to follow it, then use **Previous** to return to the earlier query. **Open record** jumps to the editor for records with a scene inspector. Flags, decisions and facts can be inspected directly in the panel.

Traces default to five steps and 100 results. The panel shows 40 rows per page. A **PARTIAL VIEW** means a result or depth limit was reached. Request up to 4,096 results or 256 steps, or trace a closer record. See [how links are traced](IMPACT.md) and [what consistency checks cover](CONTINUITY_AUDIT.md).

## Try the ferry example

This short project tests a change to one name that appears across three scenes. It also includes a deliberately unreliable sign. No model or external service is required.

Start in a separate empty project. To reuse a working copy, export your existing world first since applying **Project → New empty sky** replaces it. Select **English**, paste the following block, then **Preview** and **Apply**.

```text
Call the game "The Last Ferry".
Disable combat, inventory, journal and progression.
Set the style of Main to oasis.
Add an industrial zone named Jetty.
Add an oasis zone named Sound.
Start in Main at (0, 7).
Add a blue portal named Dock in Main at (0, -4) to Jetty at (0, 7).
Add a portal named Ship in Jetty at (0, -4) to Sound at (0, 7).
Add a portal named Landing in Sound at (0, -4) to Main at (0, 7).
Add an amber lantern named Port in Main at (-1.7, -3.5).
Add an amber lantern named Starboard in Main at (1.7, -3.5).
Add a sign named Ledger in Main at (0, 1).
Set the text of Ledger to "Ada grew up in Eastport.".
Add an actor named Ada in Main at (-2.3, 0).
Color Ada teal.
Add a line named Greeting for Ada: "Hello."
Add a choice "I need passage." to Greeting then set sailing true.
Require sailing is true for Dock.
Add a sign named Rumor in Jetty at (3.2, 1).
Add a sign named Marker in Jetty at (-2.1, 1).
Add a sign named Return in Sound at (1.4, 1).
Record fact birth: Ada's home is "Eastport" from props.ledger.text on branch dawn from day 1 to day 20.
Use fact birth in dialogue.greeting.text as "I still remember the spring tides in {value}.".
Use fact birth in props.marker.text as "Last ferry to {value}.".
Use fact birth in props.return.text as "Welcome to {value}.".
Use fact birth in props.rumor.text as "She came from {value}.".
Protect props.rumor.text for fact birth because "A false lead in the shipping log.".
Set the text of Rumor to "I saw her arrive from the moon.".
Remember decision ferries about props.ledger, dialogue.greeting: "Keep the tide references after a name change.".
Remember decision tone: "Use quiet, tentative voices.".
```

Select **Ledger**. Preview `Recall project memory.` to see [the two decisions](measurements/06-memory.webp). One watches the ledger and Ada’s greeting. The other applies to the whole project. Choose **Trace selection** to see [nine linked records](measurements/06-trace.webp). Select `props.rumor` to see [why the sign is protected](measurements/06-rumor.webp).

## Change the source first

Return to the scene. Preview this one line and leave it pending.

```text
Set the text of Ledger to "Ada grew up in Westport.".
```

Open **Review pending impact**. Select `dialogue.greeting`. [Ada still says Eastport](measurements/06-impact.webp) because only the ledger has changed. **Consistency** now lists [two issues](measurements/06-stale.webp). The fact relies on an earlier version of the ledger, and the decision about tides watches a changed record.

Choose **Back to review**, then **Discard**. Check that the design decision still applies and that Westport is the intended new value. Preview this full revision as one batch.

```text
Set the text of Ledger to "Ada grew up in Westport.".
Change fact birth to "Westport".
Confirm source for fact birth.
Repair fact birth.
Confirm decision ferries.
```

The revision explicitly updates the [fact and its bindings](LORE.md) and confirms the design decision. In **Review pending impact**, run `Trace impact of props.ledger up to 5 steps.` and select `dialogue.greeting`. Check the saved and proposed text. Confirm that the greeting still mentions spring tides and the protected sign still mentions the moon.

![Saved and draft greetings with the route from the ledger through the shared fact](measurements/06-repaired.webp)

**Consistency** now shows [zero findings for this example](measurements/06-review.webp). Return to review and **Apply**. **Undo** restores Eastport and **Redo** restores Westport in one revision. A clean report leaves open questions of tone, meaning and playability.

## Rehearse the route

Paste the whole block into the scene editor in **English** and select **Preview**. It performs nine checks and actions on a fresh simulation without changing the saved project.

```text
Rehearse the last ferry.
Expect locked Dock.
Talk to Ada.
Expect text "I still remember the spring tides in Westport."
Choose 1.
Expect flag sailing is true.
Use Dock.
Expect scene Jetty.
Use Ship.
Expect scene Sound.
```

[Inspect the successful rehearsal](measurements/06-crossing.webp). The five expectations cover the initial lock, the revised line, a flag and two destinations. Use **Play** for movement, collision and visual review. The rehearsal tests the specified sequence of game rules.

To repeat the UI regression from the project directory, run `godot --headless --script tests/continuity_studio_test.gd`. The test uses a temporary project and checks the original file hash. The optional `-- --capture` flag holds each view for a recording and prints the frame numbers under `CONTINUITY_UI`.
