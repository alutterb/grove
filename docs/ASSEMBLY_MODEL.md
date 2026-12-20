# Design from a description

Grove can model new families of **static props**. They can be a teaching instrument, a piece of scenery, a toy, an obstacle or an object linked to game rules. A fresh world still starts with a sky. No game genre, language model or account is required for the English commands.

## Try a single sentence

In **English**, try the following. Select **Preview** and inspect the result before **Apply**.

```text
Build a design named Stool at (3, 4) by stacking four slim trim boxes named Legs then a wide body box named Seat.
```

Grove figures out the centers of the layers, working from bottom to top. A single piece is centered, two make a pair on the X axis, and four make two pairs. For four pieces, the back row takes the original name and the front row adds `Front`. Foot placement uses the dimensions of a neighboring layer. Inspect support and fit, especially when adjacent layers differ greatly in size. This operation creates a recipe once. Later edits to that recipe do not re-solve the stack.

Use one, two or four boxes or balls per layer and two to twelve layers. Separate layers with `then`. Each layer needs a name, a size and one of the five color channels. Here is another complete example.

```text
Create a design named Light by stacking two dark boxes named Feet sized (0.2, 0.2, 0.2) then a large light ball named Globe.
```

A size can be a triple in meters or a named proportion.

| Description | Width × height × depth in meters |
| --- | --- |
| slim | 0.1 × 0.65 × 0.1 |
| wide | 1.6 × 0.14 × 0.75 |
| flat | 0.82 × 0.1 × 0.82 |
| tall | 0.4 × 1.1 × 0.4 |
| small | 0.28 × 0.28 × 0.28 |
| medium | 0.55 × 0.55 × 0.55 |
| large | 0.9 × 0.9 × 0.9 |

Grove derives one bounding box from the result, scaling the whole object uniformly if necessary to fit the allowed 0.1 to 12 meters per axis. Extremely thin objects may fail validation. See [named parts](ASSEMBLY_ENGLISH.md) for tapered rods, rotations, rings, patterns and incremental edits.

## Start with an idea in your own words

Open the [interactive workshop](Grove-Progress.html#artwork) and expand **Write a brief for a new object**. Describe what should be visible and what makes this design different from similar objects. The page assembles a prompt for your chosen language model. It keeps your text on the device until you decide to share it. The prompt asks for Grove English, which you can inspect and replay.

Read the response first. Use only the commands for your intended design. Send them to **English** in a spare project. Every layer, color or repetition remains editable. For a large collection, refine one piece first, add variation where it makes sense and generate copies after approving the shape. Use **Preview** and inspect the parts, scale, contacts, back view, distant form and surrounding space. Nothing in the command generator judges whether the model looks good.

### Optional selected-object model

Make or select an ordinary solid prop. Start the prompt with `@sculpting`, then begin the request with `Assemble` or include `from named parts`. Try `@sculpting Assemble a small blue observation tower with four slim supports, a wide platform and a round light on top.` Review the proposed replacement. A local model must already be available through [Grove’s model configuration](MODELS.md). The sculpting entry in `grove.agents.json` selects a provider, default model and specialist instructions. No weights ship with the project.

Local generation uses a small layer schema. The prompt includes the project mood. A reply can propose boxes and balls in layers. Grove computes the positions. The model cannot use this route to edit a quest or another prop. The compiler retains an existing mesh’s bounds, collection, seed and colors. A bare prop gains bounds based on the new geometry. A locked design must be unlocked first. Imported models retain their separate import workflow. Use the English distance controls to add LOD thresholds to an ordinary prop that had none.

To use another model by hand, pass `--select props.ID --prompt "@sculpting Assemble …"` to [`tools/direct.gd`](AUTHORING.md#run-from-a-coding-assistant). It prints a prompt to review and transfer manually. Preview the returned JSON patch with `--role sculpting --ops /path/to/patch.json`. This prompt describes the named-part data structure directly, including rods and rings. It receives the selected ID, the recipe template and a short style summary. Inspect the returned patch, particularly size and palette. The tracker prompt produces English instead, for use in **English** mode.

## What the tests established

| Test | Observation |
| --- | --- |
| [Two independent briefs](measurements/05L-briefs.json) | Two language agents used the English manuals and format constraints, without engine access or rendered feedback. They produced a [survey drone](measurements/05L-lens-first.txt) and [concert harp](measurements/05L-lyra-first.txt). The harp initially failed because the palette preceded the first solid. The compiler now accepts either order and still rejects an empty design. The original texts compile unchanged in English and Brief. |
| [Small local models](measurements/05L-inference.json) | Two local GGUF models each tried a two-ball snow figure and a supported bench. Three of four proposals compiled. **Zero of four** met the requested shape and arrangement on inspection. One model used boxes for snowballs and stacked the supports on the seat. The other proposed extra geometry and a duplicate name. These four observations are too few to estimate general model quality. |
| [Workshop collection](measurements/05L-gallery.json) | Eight designs use 45,308 near, 17,392 middle and 9,008 distant triangles. The saved player pack instantiated all eight and retained their bounds, positions and collision. The pack has no goals. |
| [Scale](ASSEMBLY_SCALE.md) | Six originals, 384 distinct variants and 768 placements of those variants. All 1,152 generated meshes reproduced after reopening. The test ran headlessly. |
| [Export](measurements/05L-exchange.json) | Blender and Godot opened 24 GLBs. The archive includes a placement manifest and three geometry levels per prop. |

The two drafting exercises used different systems, prompts and objects. They do not constitute a controlled model comparison. The six workshop starters were deliberately authored and inspected. A large number of geometric variations does not establish visual variety or art direction. The 05L examples used vertex colors, planar UVs and a box collider. For 05M see [portable materials and fitted collision](PORTABLE.md). Individual components cannot animate independently through this feature. Broader prompt fidelity, human art review and device performance are still open.

## Test a real interaction

Launch the [link study](measurements/05L-Link.pck) with `godot --main-pack docs/measurements/05L-Link.pck` and press **E**. The harp directly ahead is a console with an existing objective. The compiler gave it the Lyra design, changed its diadem and resized it. Its target ID, collision, interaction and objective survived. The other harp is the source object. This example exercises a game flag. It does not simulate an instrument or play music.

The [probe](measurements/assembly_link.gd) finds the revised model using the player camera, injects the E key in the standalone player, and verifies the `heard` flag. The [record](measurements/05L-briefs.json) includes the setup and revision commands.

## Reproduce the evidence

Run from the project root with Godot 4.8. Supply a **new empty folder** for each gallery test. Append `--render` to the gallery or blind test on a display with a 740 × 740 window and the compatibility renderer to capture four views per prop. Omit `--headless` for that run.

```sh
godot --headless --script tests/assembly_english_test.gd
godot --headless --script tests/assembly_model_test.gd
godot --headless --fixed-fps 60 --script tests/assembly_studio_test.gd
godot --headless --fixed-fps 60 --script docs/measurements/assembly_scale.gd
mkdir ../workshop-output ../brief-output
godot --headless --script docs/measurements/assembly_gallery.gd -- "$PWD/../workshop-output"
godot --headless --script docs/measurements/assembly_blind.gd -- "$PWD/../brief-output"
godot --headless --script docs/measurements/atelier_copy.gd -- "$PWD/docs/Grove-Progress.html"
godot --headless --script tools/export_assets.gd -- "$PWD/../workshop-output/Workshop-Eight.json" "$PWD/../models.zip" "Export all assets as GLB with all detail levels."
```

The optional [free-form probe](measurements/assembly_inference.gd) takes installed model names after `--` and reports each outcome, including rejections. Review the part geometry against the original brief. The full regression suite checks validation and permission boundaries independently of creative accuracy.
