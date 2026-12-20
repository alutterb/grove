# Terrain, architecture and mesh detail

Use **Local LLM** for one selected zone or prop, or **AI team** for several named targets. These roles work in a blank project with all gameplay systems off. Each can change one field on one existing record.

| Specialist | Example target | Permission and field | What it controls |
| --- | --- | --- | --- |
| [Terrain](TERRAIN.md) | `zones.main` | `terrain` | Biome, walking slope, named hills, basins, pads and paint patches |
| [Architecture](ARCHITECTURE.md) | `props.haven` | `building` | Footprint, wall height, style, doors, partitions, windows, roof, roof and trim colors, floor color and occlusion |
| [Detail](LOD.md) | `props.vessel` | `lod` | Near and far distances for reducing the rendered mesh detail |

Each role has a system instruction and model setting in [grove.agents.json](../grove.agents.json). Follow the [local model setup](MODELS.md) to assign different models or share one. **Brief** and **English** work offline without any model.

## Try three independent edits

Start with **Project → New empty sky**. Choose **Brief**, paste these instructions, preview and apply.

```text
Raise a hill named Ridge in Main at (-18, -16) by 2 meters with radius 6.
Set the maximum slope of Main to 32 degrees.
Build a lodge named Haven at (0, -10). Give Haven front and back doors.
Add a partition across Haven. Paint Haven teal.
Add a fluted urn named Vessel at (5, 3). Give Vessel 48 sides.
Finish Vessel with weathered copper.
```

Choose **AI team** and paste these assignments. Each line names the only record that specialist may change.

```text
@terrain zones.main: Make the biome here snowy.
@architecture props.haven: The doorways should be 3 meters wide.
@detail props.vessel: Simplify the mesh after 8 meters, then again at 24 meters.
```

Inspect the preview. Main should keep Ridge and its 32-degree walking limit. Haven should retain both entrances, its partition and its teal walls. Vessel should keep its original 48 sides and copper finish. Its displayed geometry changes as the camera moves away.

For the same edits without a model, choose **Brief** and use this instead of the three assignments.

```text
Set the biome of Main to snow.
Set the doorway width of Haven to 3 meters.
Give Vessel detail distances of 8 and 24 meters.
```

## Revise one target

Select Haven and start the prompt with `@architecture` to request a new entrance or a painted roof, as in `@architecture Add a new entrance.` A prompt without a leading `@name` goes to the general model. For several related changes to the same field, use a single **Brief** with commands such as `Paint the roof of Haven red. Paint the trim of Haven white.` Two AI assignments that replace the same field can conflict.

Architecture needs a walkable building. Detail needs a procedural mesh with at least 12 sides. To create either object, use English or Brief first. The three specialists cannot create records, change another selection, move a prop or write project settings.

A local specialist returns one English command in JSON. Grove compiles it against the full current draft, checks the field and target, then validates the proposal. Local prompts include only the target's ID, name and relevant settings. For zones with more than eight features the prompt includes up to eight features mentioned by name. Use a feature's exact ID when editing a large landscape. **External** uses a separate JSON patch format with a complete replacement for the selected field. Check that any pasted patch retains all settings you want to keep.

## Verification

```sh
godot --headless --script tests/site_roles_test.gd
python3 tools/verify.py --only site_roles_test --live qwen15.gguf qwen.gguf
```

The first command checks permissions, redirects, director choices, preservation of all 64 terrain features and exact replay with simulated model replies. The second needs the optional GGUF bridge and your two loaded filenames. It adds three real requests using the first model, each starting from the same unchanged design. The test compares the entire resulting world against the matching offline command.

The three requests above passed with Qwen 2.5 1.5B Instruct Q4_K_M. In an earlier trial the model copied a biome placeholder into its reply and the compiler rejected it. The biome prompt now offers complete commands for the five supported biomes. Other wording and models can produce different results. Check the target, numbers and units before applying.
