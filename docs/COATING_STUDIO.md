# Inspect materials and collision in Studio

Choose **Project → Surfaces and collision** or enter `Inspect surfaces.` in English or Brief mode. In the [Asset library](ATELIER_STUDIO.md) or [Design workshop](ASSEMBLY_STUDIO.md), **Surfaces & collision** opens the selected design. Starting in an empty world gives you a sample. You can browse and try drafts without placing it.

| Request | What opens |
| --- | --- |
| `Inspect surfaces of Orbit.` | A material preview of a saved design |
| `Show materials of props.orbit.` | The design with this exact ID |
| `Show collision of Orbit.` | The object's current collision shape over its rendered geometry |

Enter each inspection request on its own. From a pending proposal, use **Inspect surfaces and collision** in the review panel instead. The proposal opens read-only. Return to the scene to apply or discard the changes.

## Give one part a distinct surface

1. Start in a blank project. Choose **Project → Design from parts**, select the [Orbit desk fan](../addons/grove/patterns/orbit.txt), choose **Send to English**, then **Preview** and **Apply**.
2. Enter `Inspect surfaces of Orbit.` Select **Part / Blades** in the **Surface** menu. Choose **Layer materials** and **Try here**.
3. Drag the model to turn it and scroll to zoom. Sweep **Key light** across the blades to see scratches and reflections. Switch between **Materials** and **Base colors** to compare the result with the palette. **Reset view** restores the initial angle, zoom and light.
4. Choose **Send to English**. The draft in the main editor is editable. Choose **Preview**, follow **Inspect surfaces and collision**, and select the assignments in the list. Return to the scene and choose **Apply** to save the whole edit in one revision.

With the original Orbit selected, the draft reads

```text
Apply oak material to props.orbit.
Apply enamel material to the body of props.orbit.
Apply brass material to the trim of props.orbit.
Apply steel material to part Blades of props.orbit.
```

The **Neck** inherits brass from the trim channel. The **Blades** belong to the body channel but have their own steel assignment. Select **Clear material** on the blades and try it locally to see the enamel underneath. Choose **Revert trial** to restore steel. Select **Change roughness** for a single-property edit or **Custom material** for an editable replacement recipe.

**Try here** compiles one draft at a time against the current project. Selecting another draft or target replaces the local trial. To combine changes, send the instructions to the English editor and add more lines before previewing. A starter includes its creation instructions in the draft. If you have unsent text, Grove asks you to repeat the action before replacing it.

Generated radios, cabinets and plants accept whole-object materials. Named part and channel targets are available on assemblies. A locked design offers an unlock draft. See [material commands](COATING_ENGLISH.md) for collection-wide edits, parameter ranges and the legacy finish workflow.

## Read the maps

The thumbnails show the assigned base color, tangent-space normal and packed ORM maps. Red in ORM represents ambient occlusion, green represents roughness and blue represents metallic response. A value of **map** means the corresponding property varies with the texture. The triangle and draw surface counts refer to the inspected visual mesh. The assignment count can be higher than the number of draw surfaces if an assignment covers no visible parts at that distance.

The inspection camera uses its own lighting. Check the game scene for final lighting and appearance. [Material generation and imports](COATING.md) describes texture sizes, source credits, mapping seams and memory use.

## Compare physical shapes

Open `Show collision of Orbit.` The default box is one solid volume. Its twelve display triangles illustrate that box. Choose **Fit collision / Near** and **Try here** to compare it with the actual fitted triangles. Switch to **Collision only** for an unobstructed view. The **Near**, **Mid** and **Far** menu beside the view mode selects the visible mesh independently of the collider.

Send the fitted collision draft to English, preview and apply it. Reopen the inspector, choose **Part / Blades**, then **Exclude part** and **Try here**. The physical blades disappear. **Stripes** is a separate named detail and stays in the near collider. For a shorter route, preview both lines as one proposal.

```text
Use fitted collision for props.orbit at near detail.
Exclude part Blades from collision on props.orbit.
```

| Shape on the original Orbit | Physical geometry |
| --- | --- |
| Default box | One box |
| Fitted at near detail | 6,564 triangles |
| Fitted at far detail, no exclusions | 1,384 triangles |
| Fitted at near detail with Blades excluded | 5,892 triangles |

**Include part** restores an excluded part at levels where it exists. **Box collision** returns to the default and clears exclusions. The fitted shape is static. Check actual movement and clearance in play mode before using a detailed collider across many instances.

## Reproduce the editor checks

Run from the Godot project directory.

```sh
godot --headless --fixed-fps 60 --script tests/coating_studio_test.gd
```

The test uses a disposable world, compares the overlay's vertex buffer with the runtime collision faces, verifies material inheritance and local trial isolation, and checks apply, undo, redo and reopening. To capture the same sequence on a graphical display, choose an unused output path.

```sh
godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 1280x800 --fixed-fps 20 --write-movie ../surface-review.avi --script tests/coating_studio_test.gd -- --capture
```

The final `COATING_UI` JSON line contains the command drafts, collision counts and frame markers, including the light sweep and collision rotations.
