# Build a mechanic from a description

Start with an ordinary prop. Decide what should change, what the player should see and which other objects should react. Grove stores the behavior once and remembers the state and tuning of each copy separately.

## Make a gate that remembers three turns of a knob

Start in a fresh project. Preview this block in **English**, open **Inspect components and tests**, and try using the knob. After the third turn, the gate should unlock and the glow should be visible. Apply the design to try the gate in play.

```text
Add an empty scene named Yard.
Add a sphere named Knob in Main at (0, 2).
Add a portal named Gate in Main at (3, 1) to Yard at (0, 0).
Require ready is true for Gate.
Create component Clockwork with goal=3.
Give Clockwork a state count of 0.
Give Clockwork a state dwell of 0.
On use of Clockwork set count = count + 1, flag_ready = count + 1 >= goal.
On tick of Clockwork set dwell = dwell + dt * flag_ready.
For Clockwork set shader red = count / goal, blue = 0.4, glow = 1.
Test Clockwork after 3 uses and 4 ticks of 0.05 seconds expect count = 3, flag_ready = true, dwell = 0.2.
Attach Clockwork to Knob.
```

Run this second block in the [game checks editor](CHECKS_STUDIO.md). It verifies a link to the gate, tries an early exit condition and follows the successful path into Yard. This is the same example exercised by the [integration test](../tests/components_test.gd).

```text
Check the world.
Check component Clockwork.
Expect a link from components.clockwork to props.gate within 2 steps.
Expect no continuity findings.
Rehearse Clockwork.
Use Knob.
Expect locked Gate.
Use Knob.
Expect component Knob count is 2.
Use Knob.
Advance components by 4 ticks.
Expect component props.knob dwell is 0.2.
Expect unlocked Gate.
Use Gate.
Expect zone Yard.
End rehearsal.
```

The four explicit ticks advance the component clock by 0.2 seconds. Other gameplay timers remain paused. Use a playthrough for travel distance, real input timing and line of sight.

## Choose a workflow

- **Your own words** — Select an object and open [Component lab](COMPONENT_STUDIO.md). Try *Make the glow fade slowly after I stop turning the knob. Leave the gate permanently unlocked after the third turn.* Use **Local LLM** or **External**. See [model setup and command line](COMPONENT_MODELS.md) for the separate component profile and how to review the exact same reply twice.
- **Reproducible edits** — Use [English and Brief](COMPONENT_ENGLISH.md) offline. Share a definition or tune one copy. A model edit on a shared object normally creates a copy for the selected object. Use **Edit shared** to change the common rule.
- **Fine control** — Inspect [formula inputs and outputs](COMPONENT_FORMULAS.md) and [surface channels](COMPONENT_SHADER.md). Check the generated GDScript, material and test cases before applying. Review the effect on other objects. Undo and redo are available after applying.
- **Play a complete example** — Try [The Orrery](COMPONENT_RUNTIME.md) or [Borrowed Sun](COMPONENT_GARDEN.md). Both include [English source](../examples/components/) and [ready-to-play packs](measurements/07-games/). The [interactive tracker](Grove-Progress.html#cp7) includes captured gameplay, model results and a timing experiment.

## Export a native kit

Run from the Grove project directory. Supply an unused absolute ZIP path. The optional last argument selects a world. Omit it to export the open project's saved `world/game.json`.

```sh
godot --headless --script tools/export_components.gd -- "$PWD/Orrery-kit.zip" "$PWD/docs/measurements/07-games/Orrery.json"
```

The kit contains native scripts and any generated shaders alongside their definitions. A host project must provide the inputs, invoke the behavior and apply the outputs. For a playable game, open the complete example instead.

## What this release covers

The model proposes data and formulas. Grove compiles them to native Godot code. Supported events are prop use and fixed 20 Hz updates in the active zone. Shaders change the rendering and leave collision geometry alone. Actor, scene and physics callbacks, arbitrary GDScript execution and access to other engine APIs remain outside the component interface.

In the [six local model trials](measurements/07-models.json), four proposals were valid and two met the full requested behavior. Compare the result in play with the description. The small-model results do not predict accuracy on a different model. The [measurement record](measurements/07-extensions.json) distinguishes live model output, deterministic examples, replayed replies and rendering tests.
