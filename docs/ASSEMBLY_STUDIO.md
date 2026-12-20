# Design workshop

Use **Project → Design from parts** in the Grove editor, or submit `Open the design workshop.` in English or Brief mode. The workshop opens the selected assembly if there is one. Otherwise it shows starter designs. **New design** returns to the starters from a saved object. Exploring a starter takes place in a separate empty world and leaves your project unchanged.

## Start with three parts

Choose **Start small**, then **Create this design → Send to English**. The editor receives the entire recipe. You can also paste it directly.

```text
Create a design named Token sized (1.2, 0.6, 1.2) at (0, 0).
Add a body rod named Disk to Token from (0, 0, 0) to (0, 0.3, 0) with radius 0.6.
Add an accent ring named Rim to Token at (0, 0.3, 0) around y with radius 0.52 and tube 0.055.
Add a light ball named Inset to Token at (0, 0.32, 0) sized (0.6, 0.42, 0.6).
```

The first line places the whole object in the scene. Each following line describes geometry in local coordinates, with Y pointing up. Edit the name everywhere it appears and adjust scene coordinates to suit your project. If there is an unsent request, repeat **Send to English** to confirm replacement or go back to keep editing.

Choose **Preview**. Open **Inspect named parts** in the review panel to check the proposed geometry. Inspection during review is read-only. Return to the scene and choose **Apply** to save all the instructions as one revision, or **Discard** to keep the previous world.

## Understand a design before editing it

The other starters are [Orbit](../addons/grove/patterns/orbit.txt), a desk fan, [Brass](../addons/grove/patterns/brass.txt), a telescope, [Bloom](../addons/grove/patterns/bloom.txt), a lamp, [Haven](../addons/grove/patterns/haven.txt), a pavilion, [Vector](../addons/grove/patterns/vector.txt), a locomotive, and [Tide](../addons/grove/patterns/tide.txt), an airship. Each link opens its English source. The same geometry tools work across all six.

1. Preview and apply Orbit. Submit `Show parts of Orbit.` or select the object in the [Asset library](ATELIER_STUDIO.md) and choose **Inspect 25 named parts**.
2. Select **Blades** and choose **Highlight part**. Amber marks all four blades. A single named part can generate many visible pieces. Other entries, such as **Stripes**, are independent even when they occupy the same area. **Show palette** restores the inspection colors. Highlighting changes only the viewer.
3. Drag the model to rotate it and scroll over it to zoom. Choose **Near**, **Mid** or **Far** to check triangle counts and visibility. For example, **Stripes** only appears at near detail. The selector uses the actual mesh for each level and leaves game settings intact.
4. Choose **Change channel → Send to English**. Review `Set the channel of part Blades of props.orbit to accent.` and preview it. Only the four blades change their palette channel. Apply to keep it.

Rows show shape, channel, repeated piece count and visibility. Select a row to inspect geometry and any anchor, rotation, repetition or variation settings. The action menu offers editable examples. On a starter, an action appends its instruction to the complete creation recipe. On a saved object, the same action targets its precise ID. A locked object offers an unlock draft first.

## Revise one copy or a collection

Select **Make copies** on the saved Orbit. Check the proposed placement against existing scenery before applying. Then enter the following requests separately, previewing and applying each change.

```text
Create 12 copies of props.orbit named Moons at (-6, 3) in 4 columns spaced 3 meters with seed 8.
Show asset library for Moons.
Give props.moons_1 the ember palette.
Set the channel of part Blades of the Moons collection to light.
```

The first line is the **Make copies** draft. Run it once. The second opens the collection for inspection. Return to the scene to continue. The third changes the first copy's palette and clears its individual color overrides. The fourth edits all unlocked members of Moons. You can also choose **Edit across collection** on a copy and edit the resulting instruction. The original Orbit stays independent. **Undo** reverses one applied revision at a time.

These designs are static prop meshes. Naming blades makes them individually addressable during design. Rotation during gameplay would require separate behavior and an independently movable component. The built-in English commands use a defined vocabulary of boxes, balls, rods, rings and their positioning and repetition rules.

## Reproduce the editor check

From the project directory run

```sh
godot --headless --fixed-fps 60 --script tests/assembly_studio_test.gd
```

The test uses a disposable project and checks all seven starters, the actual preview and save path, highlights, a single part edit, placement of twelve copies, three detail levels, a palette change, undo, redo and reopening. To record the same workflow, use a graphical display and an unused output path.

```sh
godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 1280x800 --fixed-fps 20 --write-movie ../design-workshop.avi --script tests/assembly_studio_test.gd -- --capture
```

The final `ASSEMBLY_UI` JSON line includes frame markers, recipe digests, part and piece counts, measured triangle counts and the actual English drafts.
