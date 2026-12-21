# Component lab

Try an interaction on one object before you save it. The lab shows the generated GDScript, shader, tests and proposed changes. The starting project stays empty until you apply an edit.

## A first interaction

1. In the full Grove editor, choose **English**. In a spare project, paste the following two lines, choose **Preview**, then **Apply**.

```text
Add a blue sphere named Sol at (-1.4, 0).
Add a sphere named Luna at (1.4, 0).
```

2. Select Sol in the world tree. Open **Project → Component lab** or preview `Inspect components.` in English or Brief. The upper left selector should show **Sol**. You can search by name, object ID or scene. The selector keeps your current target and lists up to 128 objects at a time.
3. In the lab, choose **English → Try a sample**. Check the instructions and click **Preview**. In a project with no existing Prism definition, this creates the following draft.

```text
Create component Prism with goal=3.
Give Prism a state count of 0.
On use of Prism set count = mod(count + 1, goal + 1), flag_ready = count + 1 == goal.
For Prism set shader red = 0.04 + 0.8 * (count / goal), green = 0.12 + 0.65 * v, blue = 0.85 - 0.75 * (count / goal), glow = 0.1 + 0.5 * (count / goal), roughness = 0.3.
Test Prism after 2 uses expect count = 2, flag_ready = 0.
Test Prism after 3 uses expect count = 3, flag_ready = 1.
Test Prism after 4 uses expect count = 0, flag_ready = 0.
Attach Prism to props.sol.
```

4. Click **Use object** three times. The sphere changes color and the flag `ready` turns on. A fourth use returns the counter to zero and clears the flag. **Reset** starts the local trial over. **Tests** shows six assertions across three independent cases.
5. Choose **Back to review**. The scene editor still has the proposal. **Inspect components and tests** returns to the draft. Use **Apply** to save, or **Discard** to abandon it. The editor’s ordinary **Undo** and **Redo** controls step through accepted changes.
6. Select Luna. In the English editor, preview the following pair of instructions, then choose **Inspect components and tests**.

```text
Attach Prism to props.luna.
Tune goal on props.luna to 5.
```

Luna takes five uses to charge. Sol still takes three. **Rules** shows which parameter values the selected instance overrides. The saved definition tests use their own input values or the definition defaults. To test an override directly, add an expectation using that parameter value in [component English](COMPONENT_ENGLISH.md). Return to review and apply the attachment before trying the next exercise.

## Describe a change in your own words

Open the lab for Luna. The model works on the object named in **Object** and its current attachment. The **Component** selector lets you audition another definition on the object. An audition alone cannot replace the current attachment. The **Attach**, **Detach** and **Replace** buttons put an editable request in the English field.

A model edit to a component shared by several objects normally creates a separate copy for the selected object. Choose **Edit shared** to revise the common definition instead. **Standalone** gives you a test sphere and creates an unbound definition. You can attach that definition later.

**Local LLM** uses the configured local component specialist. Enter a model ID if you want to override the configured default. Try this request, then choose **Generate**.

> Give this sphere rings of blue light that drift toward the sky. Keep the charge mechanic and its tests.

**External** lets you use the same request with a different model. Choose **Prepare request** and inspect the context before copying it. It can contain theme notes, relevant decisions and the selected definition. The lab never sends the copied text to an external service. Paste a JSON reply below and click **Review reply**. **Edit request** returns to the original description.

For a repeatable exercise, skip the model and use these two sample replies. The first breaks the saved counter tests.

```json
{"id":"prism","use":{"count":"0"}}
```

The lab shows the failed expectation in the preview. You can apply the edit or discard it. For this example, discard it, reopen the original request and try this second reply.

```json
{"id":"prism","look":{"red":"0.18 + 0.17*sin(y*30-time*4)","green":"0.5+0.48*sin(y*30-time*4)","blue":"0.95","glow":"0.25 + count / goal"}}
```

The new proposal adds moving rings to Luna. **Changes** shows the new definition and the updated attachment. The name is `prism_copy` if that ID was unused. Sol retains the original definition. You can review these changes before accepting them.

## What the trial measures

- The lab renders one object with the proposed material. Drag to rotate it and scroll to zoom. The material’s shader clock advances independently of the gameplay controls.
- **Use object** triggers the attached component once. **+1 second** advances 20 steps of 0.05 seconds. The distance slider positions a simulated player along positive X from an object at the origin. Changing the distance takes effect on the next action.
- The trial has its own component state, player health and flags. Changing targets, resetting, or leaving the lab clears that state. It does not run surrounding objects, movement, collision, dialogue or world conditions. Use **Play** in the scene editor to test those interactions together.
- **GDScript** and **Shader** show the generated code. Copying is read-only. Revise behavior through English or another proposal. See the [formula reference](COMPONENT_FORMULAS.md) and [shader guide](COMPONENT_SHADER.md) for the supported inputs and outputs.

## Two more projects

In a separate copy of Grove, choose **Project → Component study · Orrery** or **Project → Component study · Garden**. The corresponding requests are `Open the Orrery example.` and `Open the Garden example.` Each builds a draft from an empty world. Applying it replaces your current world. You can read the exact [Orrery instructions](../examples/components/orrery.txt) and [Borrowed Sun instructions](../examples/components/garden.txt).

For the regression test, run `godot --headless --script tests/component_studio_test.gd` from the project directory. It opens a disposable project and exercises the panels, the sample above, both study launchers, an external reply and a simulated local provider. The local-provider check verifies editor wiring. It makes no claim about a particular model’s creative quality.
