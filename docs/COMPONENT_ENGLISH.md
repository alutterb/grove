# Create and reuse a component in English

A component describes what happens when someone uses an object or as time advances. A definition can be shared across many props. Each prop keeps its own state. Global flags let one prop affect another, including an object in another scene.

In the full Studio editor, select **English** and paste one instruction per line. **Brief** also accepts these instructions as sentences in a paragraph. Review the proposal before applying. All the examples below run offline. You can also ask the component specialist to draft a behavior in your own words, then fine-tune the proposal with these commands.

## Start with a switch

Try this block in a fresh empty project. It creates a switch, a locked exit and the scene beyond it.

```text
Add an empty scene named Beyond.
Add a portal named Exit in Main at (0, -6) to Beyond at (0, 5).
Add a console named Switch in Main at (0, -2).
Create component Relay.
When Relay is used, toggle flag_unlocked.
Test Relay after 1 use expect flag_unlocked is true.
Test Relay after 2 uses expect flag_unlocked is false.
Test Relay after 1 use with flag_unlocked=true expect flag_unlocked is false.
Attach Relay to Switch.
Require unlocked is true for Exit.
```

Use the switch once to open the exit. A second use closes it. A third lets you travel again. Inside a component the flag is named `flag_unlocked`. Other Grove systems refer to it as `unlocked`. This lets a component change whether an existing door, pickup or dialogue option is available.

The three tests start from independent snapshots. The third supplies its own initial flag to check a player returning with the exit already open.

## Reuse a counter with two different thresholds

In another empty project, enter this as one proposal.

```text
Add a console named Dial at (0, 2).
Create component Tuner.
Give Tuner a parameter goal of 3.
Give Tuner a state count of 0.
On use of Tuner set count = count + 1, flag_open = count + 1 >= goal.
For Tuner set shader red = count / goal, blue = 0.4, glow = 1.
Test Tuner after 3 uses expect count = 3, flag_open = 1.
Attach Tuner to props.dial.
Add a lantern named Second at (3, 2).
Attach Tuner to it with goal = 5.
```

**Dial** sets the flag after three uses. **Second** needs five. They share the same behavior and shader. Using Dial leaves Second’s count untouched. Both write the same global flag, so the next use of Second can turn that flag off. For a signal that stays on, change only that output.

```text
On use of Tuner set flag_open = flag_open or count + 1 >= goal.
```

All outputs of a single event read the values at its start. On the third use the previous count is 2. That is why both expressions use `count + 1`. A later authoring command that changes just one output leaves the other formulas in place.

### Change one prop

Select Dial in the full editor. Preview `Tune goal on it to 7.`, apply and then try `Reset parameter goal on it.` to restore the shared value. The word `it` can also mean the prop most recently created or targeted in the current request. Use `props.dial` to identify the object explicitly. A project-level definition cannot be changed from the isolated single-object editor.

### Change the default and keep the tests useful

Starting with the original counter, try `Set parameter goal of Tuner to 5.` alone. The saved expectation for the third use will fail. The [component lab](COMPONENT_STUDIO.md) reports the failure, and you can still apply the edit. If the different threshold is intentional, change the definition and its expectations in the same proposal.

```text
Set parameter goal of Tuner to 5.
Remove test 1 from Tuner.
Test Tuner after 3 uses expect flag_open=0.
Test Tuner after 5 uses expect flag_open=1.
Test Tuner after 2 uses with goal=2 expect flag_open=1.
```

The tests refer to the shared definition. Parameter overrides in a test apply only to that case. An object’s explicit override remains in effect until reset. To replace a whole suite, enter `Clear tests for Tuner.` followed by new cases.

### Make a separate version

This alternative also starts from the original counter. Detach the existing component from Dial before attaching the copy. Second continues using Tuner.

```text
Duplicate component Tuner as Pointer.
Clear tests for Pointer.
Set parameter goal of Pointer to 8.
Set state count of Pointer to 2.
When Pointer is used, increase count by 2.
On use of Pointer set flag_open to count + 2 >= goal.
For Pointer set shader green = max(0, min(count / goal, 1)), and glow = abs(sin(time)).
Remove shader blue from Pointer.
Test Pointer after 3 uses, expect count=8, flag_open=true.
Detach Tuner from props.dial.
Attach component Pointer to props.dial.
```

A prop can have one component. For several effects on one object, define multiple outputs. Use `Detach component from Second.` to release that object. Once no objects use Tuner, `Delete component Tuner.` removes the definition.

### Apply the behavior to a group

With Tuner available, create a row of twelve pads. Each needs one more use than the last.

```text
For each number from 1 to 12:
Add a box named Pad{n} at ({n}, -4).
Attach Tuner to it with goal = {n}.
End repeat.
```

A [series](SERIES.md) expands inside the same proposal. A reference that cannot be resolved identifies the failed iteration. No earlier iteration is committed on its own.

## Animate a buoy

Try this in another blank world. The state advances at a fixed 20 ticks per second during active play in the current scene. Here it raises the visible mesh over half a second. Using it toggles a pulsing glow.

```text
Add a sphere named Float at (0, 0).
Create component Buoy with rate=2, height=1.
For Buoy set state drift=0, active=0.
When Buoy is used, toggle active.
On tick of Buoy set drift = clamp(drift + rate * dt, 0, height).
For Buoy set shader lift = drift, glow = active * (0.5 + 0.5 * sin(time)).
Test Buoy after 1 use and 10 ticks of 0.05 seconds at distance 2 with rate=1 expect active=1, drift=0.5.
Attach Buoy to it.
```

This test uses half the default rate, so ten ticks raise the visible mesh by half a unit. In the actual scene it rises one unit in that time. Shader displacement leaves the collision shape in place.

## Reference

Use short names such as `tuner` or `pulse_2`. Begin with a letter and use letters, numbers and underscores, up to 48 characters. English normalizes identifiers to lowercase. Give each parameter and state variable a unique name. Reserve the built-in names and the prefix `flag_` for the engine.

| Input or output | Meaning |
| --- | --- |
| Parameter | A shared numeric default. Tune it on a particular prop when needed. |
| State | A numeric value kept separately on each bound object. |
| `uses` and `time` | Prior use count and elapsed gameplay time for this instance. |
| `x`, `z`, `distance` | Horizontal player coordinates and distance from the object. In scenes with explicit elevations, distance includes the vertical gap. |
| `dt` | Duration of the current tick in seconds, or zero on use. |
| `hp` and `speed` | Player health and this object’s movement multiplier. |
| `flag_name` | Global flag read as 0 or 1. Writing a nonzero value sets it. |
| `heal` | Health change, rounded to whole points. Health stays between 1 and 100. |
| `speed` as output | Movement multiplier, clamped between 0.1 and 5. Active factors in a scene combine. |
| Shader | `red`, `green`, `blue`, `glow`, `lift`, `roughness` or `metallic`. Inputs include parameters, state, UV coordinates `u` and `v`, local vertex coordinates `x`, `y` and `z`, plus shader `time`. |

Use [formulas](COMPONENT_FORMULAS.md) for conditions and numeric rules. A bare `Test Tuner expect count=0.` checks initial state. For longer tests, supply use count, tick count, time step, distance and any overrides in that order. Each test runs uses first and ticks second. Expectations can read state, flags, `hp`, `speed`, `uses` and `time`. These local tests do not move a player through the world. Use a [rehearsal](REHEARSAL.md) or Play for larger interactions.

To remove an unused field, try `Remove parameter height from Buoy.` in the same edit that replaces every formula and override that references it. Use `Clear tick for Buoy.` to remove tick behavior or `Clear shader for Buoy.` to restore the ordinary material. A single output can also be removed with `Remove tick output drift from Buoy.`

Run `godot --headless --script tests/component_english_test.gd` from the project directory to check authoring, persistence, tests, state changes, independent instances and travel through a controlled portal.
