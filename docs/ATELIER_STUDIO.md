# Inspect and revise generated assets

The **Asset library** is a visual index of generated cabinets, radios and potted plants in the current project. Each design remains an ordinary object in a scene. A single scene can combine several families, and a collection can span multiple scenes.

## Start in the empty sky

1. Open the full Grove editor. Choose **Project → Asset library** or enter `Show asset library.` in English or Brief mode.
2. If the project has no generated designs, the library displays six examples. Select a design, drag its large preview to rotate it and scroll over the preview to zoom. Choose **Reset view** to return to the starting angle.
3. Choose **Draft this design** to prepare one object or **Draft set** to prepare twelve related objects. Grove places an editable instruction in the English field. If the field contains an unsent request, repeat the action to confirm replacement or go back to keep the original.
4. Edit the position, count, spacing, seed or palette. Choose **Preview**. Follow **Inspect asset library** in the review panel to check the proposed designs. The preview library is read-only.
5. Return to the scene. Choose **Apply** to save the whole proposal as one revision, or **Discard** to keep the previous world.

Opening a starter gallery never adds objects to the project. The example coordinates assume empty space. In an existing scene, review clearances and adjust the starting point before applying.

## Browse a large collection

The grid shows six objects at a time. Select **Previous** or **Next** to change pages. Search across scenes by display name, ID, zone, design name, family, collection, palette, seed or lock state. The filter matches text fragments. For instance, `Echo 1` will also find Echo 10.

| English request | Result |
| --- | --- |
| `Show asset library.` | Open the page containing the selected generated prop, if present. |
| `Inspect the asset library for Echo.` | Show matching designs anywhere in the project. |
| `Browse asset library for locked.` | Find designs with active locks or “locked” in a searchable field. |
| `Open asset library for plants at mid detail.` | Inspect a matching plant at medium detail. |
| `Show asset library for Echo 2 at far detail.` | Inspect the simplified distant mesh. |

The large viewer shows prop tint and palette under fixed inspection lighting. Hover over the color strip for the body, trim, accent, dark and light colors. The inspector reports the dimensions including scale, the triangle count for the selected detail and its configured camera distance. Objects with distance detail disabled show the fixed mesh. Changing this view leaves gameplay settings intact.

Choose **Find in scene** to frame the selected mesh in its own zone. Check surface finishes, adjacent geometry, placement, shadows and scene lighting there. **Project → Assets and builds** also covers other mesh and media types.

## Protect one design while revising the rest

Starting with the first radio example, choose **Draft set**, preview and apply. The default instruction is

```text
Create 12 radios named Echo in 4 columns at (-4, -4) spaced 2.5 meters apart with seed 40 and lagoon palette.
```

Select Echo 1. Choose **Ember** and **Draft palette edit**, then preview and apply. In the library choose **Draft lock**, then preview and apply again. The drafted commands target exact prop IDs. Assigning a named palette clears individual color overrides. Locked designs retain their palette during a collection edit. Choose **Draft unlock** to revise one again.

The same three changes can be entered directly. Preview and apply each line separately to create three undo steps.

```text
Give props.echo_1 the ember palette.
Lock the design of props.echo_1.
Give the Echo collection the forest palette.
```

Echo 1 remains ember and the other eleven radios switch to forest. Undo the last change to restore the other radios to lagoon. The lock protects design revisions in the [asset commands](ATELIER_ENGLISH.md). Continue to use the normal editor for scene placement, relationships and behavior.

## Reproduce the editor check

```sh
godot --headless --fixed-fps 60 --script tests/atelier_studio_test.gd
```

The test uses a disposable project. It exercises the starter gallery, page navigation, English filtering, inspection of the actual meshes at all three detail levels, saved and pending worlds, palette and lock edits, undo, redo and reopening. To record the same journey on a machine with a graphical display, run the following command with an unused output path.

```sh
godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 1280x800 --fixed-fps 20 --write-movie ../asset-library.avi --script tests/atelier_studio_test.gd -- --capture
```
