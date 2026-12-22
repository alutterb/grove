# Rehearse a branch in English

A rehearsal follows the path you specify from a fresh start. Ask what happens after a player makes one choice, crosses several scenes and returns to an earlier decision. Each run creates its own in-memory player. It leaves the project, saved games and other rehearsals untouched.

## Try both sides of a decision

Open an empty world in **English**. Preview and apply these design instructions.

```text
Disable combat, inventory, journal and progression.
Add an empty zone named Garden.
Add an actor named Ada in Main at (-2, 2).
Add a line named Question for Ada: "Plant the seed?"
Add a choice "Yes." to Question if bloom is false then set bloom true -> Question.
Add a choice "No." to Question then set bloom false.
Add variant Thanks to Question when bloom is true: "Spring is here."
Add a portal named Gate in Main at (0, -4) to Garden at (0, 6).
Require bloom is true for Gate.
Add a sign named Tree in Garden at (0, 2).
Set the text of Tree to "A new leaf."
Add a goal named Listen: enter Garden then use Tree.
When Listen is complete set spring true.
```

Now enter the following block separately in **English**. Choose **Preview** to see the result in **Continuity**. Each line after the title is one step. Click a step to inspect the record it used.

```text
Rehearse Spring.
Expect locked Gate.
Talk to Ada.
Expect dialogue dialogue.question.
Expect text "Plant the seed?"
Choose "Yes."
Expect variant thanks.
Expect text "Spring is here."
Leave conversation.
Expect flag bloom is true.
Expect unlocked props.gate.
Expect zone Main.
Use Gate.
Expect zone Garden.
Expect goal Listen is incomplete.
Inspect Tree.
Expect text "A new leaf."
Expect goal goals.listen is complete.
Expect flag flags.spring is true.
```

Spring passes all 18 steps. Checking that the gate is available leaves you in Main. Only using it moves you to Garden. To test the other choice, go back to the scene and enter this second rehearsal.

```text
Rehearse Winter.
Talk to actors.ada.
Choose 2.
Expect flag bloom is false.
Expect locked Gate.
```

Try appending `Use Gate.` to Winter. The last step fails because the gate requires the bloom flag. Earlier steps remain visible. No edits are saved.

## Repeat a path across scenes

This example is specific to the optional Rain Organ project. It uses the [same series syntax](SERIES.md) available for design edits. The first note controls the last gate, even when the final note is different.

```text
Rehearse Glass route.
Use props.begin.
For each number from 1 to 239:
    Talk to actors.keeper{n}.
    Choose "Play the high note."
    Use props.onward{n}.
End repeat.
Expect zone zones.reed240.
Expect flag high1 is true.
Talk to Keeper240.
Expect variant first.
Choose 1.
Expect locked props.raingate.
Expect unlocked props.glassgate.
Use props.glassgate.
Expect zone Glass.
Use Chime.
Expect text "The city has become a bell. Its windows answer you in perfect unison."
```

The explicit path executes 729 steps, including seven expectations. When you revise a line, moving a choice may change the meaning of `Choose 1.` A quoted label continues to select its matching text and fails if that text changes. Choose the form that tests your intention.

## Step reference

Use a unique name, an ID or an explicit reference such as `actors.ada`. Explicit references avoid ambiguity when many records share a display name.

| Step | Meaning |
| --- | --- |
| `Choose build guide.` | Select a starting build by ID first if the project requires one. |
| `Talk to Ada.` | Trigger the actor's interaction in the current scene. |
| `Use Gate.`, `Inspect Tree.`, `Collect Ticket.` | Perform a prop interaction, including its usual effects. |
| `Choose 2.` | Select the second authored choice. Locked responses keep their original numbers. |
| `Choose "Yes.".` | Select an exact, unique label in the active dialogue language. A final period outside the quotes is optional. |
| `Leave conversation.` | Close the current dialogue. |
| `Expect locked Gate.` | Verify unmet authored requirements on a prop in the current scene. A missing object, a different scene or an already collected pickup fails this check. |
| `Expect unlocked Gate.` | Confirm an interaction can succeed by trying it on a disposable copy of the current state. |
| `Expect zone Garden.` | Verify the current scene. |
| `Expect dialogue dialogue.question.` | Verify the active dialogue ID. |
| `Expect variant thanks.` | Verify the conditional variant selected by the runtime. |
| `Expect text "Spring is here."` | Match the current localized dialogue text or the last inspected sign's text exactly. |
| `Expect flag bloom is true.` | Test `true`, `false` or `unset`. The first two require an actual recorded value. Conditions in the game may treat an unset flag as false. |
| `Expect item items.pass is 1.` | Verify the exact inventory count. |
| `Expect quest quests.trip is ready.` | Match the current quest stage ID or `none` before it starts. |
| `Expect goal goals.listen is complete.` | Match `complete` or `incomplete`. |

## Interpret the result

Rehearsals run the same interaction and choice rules as the player. They assume free movement within each scene and hold time still. A successful path confirms that specific sequence under those assumptions. It leaves navigation, collision clearance, deadlines in real time, combat difficulty and other possible branches untested. Use [game checks](GAME_CHECKS.md) for physical routes or [the audit](AUDIT.md) for bounded automatic exploration.

The report stops at the first failed step. A step also fails when a [game script](SCRIPTS.md) stops with an error during it, and the report gives the script, line and reason. The report shows the last 100 rows by default, placing the failure first when there is one. A truncated report still executes the entire route up to success or the first failure. Keep the expanded script within 2,048 lines including the heading and 131,072 characters.

To keep a repeatable test alongside a project, save the rehearsal text in a file and run the following from the project folder. This invocation reads the current world.

```sh
godot --headless --no-header --script tools/direct.gd -- --input spring.txt
```

Check the JSON field `passed` for the actual outcome. Invalid syntax reports `error` before any steps run. A failed logical expectation reports `passed` as false and includes the offending step in `rows[0]`. The command exits with status 1 for either failure and 0 on success.

Run `godot --headless --script tests/rehearsal_test.gd` for independent examples. The longest automated case follows 1,197 steps across 200 scenes, checks 599 explicit expectations, introduces a wrong final destination and then repeats the original route from a fresh state.

## Testing prop behavior

Run `Check component Clockwork.` at suite level for its definition tests. In a rehearsal, use `Expect component Knob count is 2.` to check the current value. `Advance components by 20 ticks.` advances just the component clock by one second. Other gameplay timers remain paused. See the [full knob and gate exercise](COMPONENTS.md).
