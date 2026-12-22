# Change one object in a large world

In [focused editing](FOCUS_LANGUAGE.md), the selected object has its full mesh, colors, material and text. The index supplies other objects’ IDs, names, kinds, locations and gameplay references. This allows you to place a sign next to a distant landmark even when the landmark’s full model has never loaded.

## Try four edits in Sky Post

Open an editable copy of [Sky Post](../examples/sky_post.brief.txt) and enter `Use focused editing.` in English. Preview each example separately. Choose **Apply** to keep it or **Discard** to return to your saved version. Follow the same pattern with your own partitioned world in any genre.

**Reshape an existing object.** The bell starts with 48 sides. This changes the mesh to 36 sides and the base material to copper. The condition that switches it to jade marble after delivery survives the edit.

```text
Focus on props.bell.
Give it 36 sides.
Finish it with weathered copper.
```

**Create a neighbor.** Once the sign exists in this proposal, “it” refers to the sign. The period inside the quotation marks stays in its message. The location comes from the bell’s indexed position in Summit.

```text
Add a sign named Guide 2 meters east of props.bell.
Set the text of it to "Ring the bell. Listen for the echo."
```

**Move an object by name.** North is another lantern. Grove calculates a position relative to that lantern when you preview. Moving North later leaves the new position of East unchanged. Use an exact ID such as `props.north` when display names overlap.

```text
Focus on props.east.
Move it 4 meters east of North.
Color it amber.
```

**Link to an existing conversation.** The lantern will open the bell’s existing dialogue, including the original speaker and effects. Review the behavior in play before keeping this design.

```text
Focus on props.lapis.
Connect it to dialogue.bell_intro.
```

## Review and scope

- One proposal may update several fields on the selected object, character or enemy, or create and customize a single new one. Select a character or enemy with its full ID, such as `Focus on actors.mara.`, or a unique name. Select another target in a separate request. To delete an unreferenced record, focus on it and enter `Remove it.` by itself.
- A goal or dialogue referencing a record can prevent deletion. Use `Use full editing.` to revise related records, create dialogue, change project settings or edit several records at once. [English commands](PHRASES.md) describes the wider vocabulary.
- The local model path uses the selected record’s real data. Other objects start as outlines, and the model can read a full record when it needs one. Grove checks the model’s role permissions and proposal scope. For example, a request to the textures specialist to set a crate’s texture to rust should show only its texture changing. Inspect the actual proposal before applying it.
- During an edit, the planner may read the selected object’s page. The 3D preview independently requests nearby objects according to your editor settings. Publishing checks the rest of the saved data too. A small preview read count cannot predict the cost of applying the revision.

## Verify the behavior

Run `python3 tools/verify.py --only focus_plan_test` from the project folder. The test compares individual proposals to full-editor results, checks cross-zone placement and rejected edits, tests a missing page and confirms the design stays unchanged during preview. With a [local model bridge](MODELS.md) running, add `--live writer.gguf artist.gguf` using your actual filenames to compare a texture proposal with its expected data.
