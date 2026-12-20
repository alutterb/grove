# Design a component in your own words

A component is a reusable set of rules and, optionally, a moving surface. You describe what should happen when a player uses an object, how it changes with time, or what the player sees. A model can propose formulas for those rules. Grove compiles the formulas to Godot scripts and shaders before it offers the change for review.

## Try a signal with two thresholds

Start in a separate, empty project. Use **English** to preview and apply these two objects.

```text
Add a console named Dial in Main at (0, 1).
Add a sphere named Stand in Main at (3, 1).
```

Select Dial in the full editor and enter `Open component lab.` Choose **Local LLM** and describe the behavior. For example, try this request.

> Give the dial a score starting at zero. Add two points each time I use it. Turn on the open flag when the new score reaches a goal of three. Make the goal adjustable. Increase the red channel with the score and make the glow pulse. Test that two uses give four points and turn on the flag.

Choose **Generate**. Inspect the proposal, including the names, formulas and tests. The local provider can make different design choices on each run. The example below uses `spark` as its ID and `goal` as its adjustable parameter.

To try the same workflow with a different model, select **External**, enter the request and choose **Prepare request**. Inspect the context before copying it to your model. Paste just the returned JSON into the reply box and choose **Review reply**. The following reply also works as a reproducible example without any model setup.

```json
{
  "id": "spark",
  "params": {"goal": 3},
  "state": {"score": 0},
  "use": {
    "score": "score + 2",
    "flag_open": "score + 2 >= goal"
  },
  "look": {
    "red": "score / 6",
    "green": 0,
    "glow": "1 + sin(time)"
  },
  "tests": [
    {"uses": 2, "expect": {"score": 4, "flag_open": 1}}
  ]
}
```

The two assignments on use read the same old score. Both calculations therefore include the added two points. The flag becomes true on use number two. The blue channel retains the default value of one.

After applying this version, return to **English**. The following request attaches the same definition to another object and tunes each threshold separately.

```text
Tune goal on props.dial to 7.
Attach Spark to Stand with goal=2.
```

Stand now needs one use. Dial needs four. Each has its own saved score. They both write the same world flag, so the last interaction controls the flag. The original test uses the definition’s default goal of three. To cover a different tuning, add an explicit test using the [component commands](COMPONENT_ENGLISH.md).

## Who will a revision affect?

| Target in the lab | Result after accepting a proposal |
| --- | --- |
| No prop | Create a named, reusable definition without attaching it. |
| An unbound prop | Create a new definition and attach it to that prop only. |
| A prop with a unique definition | Merge the specified entries into the existing definition. |
| One of several props sharing a definition | Copy the definition and its tests, apply the edits to that copy and redirect only this prop. Instance settings survive. |
| A bound prop with **Edit shared** enabled | Change the original definition in place. All its attached objects use the new version. |

Use a lowercase ID starting with a letter, up to 48 letters, digits or underscores. A new definition must have a fresh ID. For an existing definition, omit the ID or repeat the current one. There is no need to pick a name for a private copy. Grove supplies an unused suffix such as `_copy2`.

Try the following revision on Dial with **Edit shared** off.

```json
{"look":{"green":"0.2"},"tests":[{"uses":3,"expect":{"score":6}}]}
```

The original Stand keeps its green channel. Dial’s copy retains the first test and adds a second one. Try changing the score formula on Dial to `score + 1`. The first test now reports two points where it expected four. The saved game stays intact. To change that expectation deliberately, use the English test commands and revise the behavior and its tests in one proposal.

## Model configuration and scope

[Local setup](MODELS.md) covers the supported providers. The component profile sits at the top level of [grove.agents.json](../grove.agents.json) alongside `agents`. Older version 2 files without this key use the defaults shown below.

```json
{
  "components": {
    "provider": "ollama",
    "model": "",
    "system": "You design original interactive game components. Return only a JSON object with numeric formulas.",
    "permissions": ["components"]
  }
}
```

Set `model` to an installed Ollama model or use `provider` of `gguf` with a loaded filename ending in `.gguf`. A model ID entered in the lab overrides the profile for that request. The model sees the current request, relevant design decisions, project style, the selected object’s name and kind, and any existing component and parameter overrides. An invalid reply gets one correction attempt with diagnostic feedback. A disconnected provider returns its error immediately.

Component output can include `params`, `state`, `use`, `tick`, `look` and `tests`. Omitted entries survive a revision. Tests append and existing checks remain in force. A component needs at least one action, update or surface formula. See [numeric expressions](COMPONENT_FORMULAS.md) and [shader channels](COMPONENT_SHADER.md). The model reply cannot select more attachments, supply arbitrary GDScript, open files or alter the project configuration. To drive a portal, set a flag on an ordinary object and require that flag on the portal.

Use the full editor for project-wide component definitions and selecting one object within a project. The paged editor for working on a single loaded record does not have the entire component catalog available for edits.

## Command line

From the project directory with Dial already created, run these as separate previews. For the file example, save the complete `spark` reply above in `answer.json`.

```sh
godot --headless --script tools/direct.gd -- --mode component --select props.dial --prompt "Add two points on each use."
godot --headless --script tools/direct.gd -- --mode component --select props.dial --local your-model.gguf --text "Add two points on each use."
godot --headless --script tools/direct.gd -- --mode component --select props.dial --input answer.json
```

A successful preview contains the normalized reply in `design.component.reply`. Save that object and replay it using `--input` so the model does not have to generate the same result twice. Review the proposed changes and use the matching `--apply` token to commit. Use `--mode shared-component` to target an existing shared definition. After applying, inspect the generated source and tests with `godot --headless --script tools/direct.gd -- --inspect-component spark`.

## Evidence and limits

Run `godot --headless --script tests/component_model_test.gd` for deterministic tests covering selected-object edits, generated code, independent thresholds, revisions, transport errors and the one-retry policy.

The optional [local model experiment](measurements/component_models.gd) used two small GGUF models, three free-form requests each and an independent check of the returned behavior. It ran in a blank in-memory project. With the weights documented in [testing](TESTING.md) loaded in the Grove bridge, repeat it with the following command.

```sh
godot --headless --script docs/measurements/component_models.gd -- qwen15.gguf qwen.gguf
```

| Request | 1.5B model | 0.5B model |
| --- | --- | --- |
| Count by two, starting at zero | Correct through 12 uses | Correct through 12 uses |
| Switch on a flag at the third use | Invalid tick field even after retry | Invalid use expression even after retry |
| Pulse the blue channel | Compiled a clipped sine wave with a dark pause | Compiled a glow effect while blue stayed zero |

Four of six requests produced a valid proposal. Two met the exact checks. The shader comparison sampled the channel formulas at 129 times over one cycle and used a smooth sine scaled into the range from zero to one as its reference. The clipped sine also reached both endpoints. A creator may prefer that effect. The comparison tests one interpretation of the request and has no influence on the editor’s decision to offer the proposal.

An earlier exploratory counter wrapped after four uses. This led to the longer 12-use observation and a change of examples in the prompt. These six development cases illustrate model variability and cannot establish reliability for unrelated requests or larger models.
