# Fit, animate and compare characters

Open the **Grove** tab in Godot 4.8. For more space, open `studio.tscn` and run it with **F6**. Enter `Use full editing.` if the focused object editor is active. **English** and **Brief** work offline. The review tools and gesture transfer need no account, download or model.

## Try First Light in a minute

1. In an empty project, choose **Project → Motion study · First Light**. Read the [English instructions](../examples/first_light.brief.txt) and **Apply**. If you already have work in the editor, export it first. Applying the example replaces the open world.
2. Enter `Compare Ada, Ivo and Sol.` on its own and press **Preview**. All three wave. Sol uses the opposite hand. Choose **Orbit**, try half speed and watch the attachments. Select **Done**.
3. Enter `Set the triangle budget for Main to 13,000.` and preview. Grove reports the scene is 1,664 triangles over. This proposal changes nothing.
4. Replace the input with the next three lines. Preview, inspect the numbers under **Project → Assets and builds → Inspect geometry budgets**, then **Apply**.

```text
Set Ivo’s leg length to 105%.
Give Ivo simple detail.
Set the triangle budget for Main to 13,000.
```

5. Enter the following instructions together. Preview, apply and enter `Compare Ada and Ivo.` as a separate view command. The salute meets each brow. **Done → Undo** restores the wave while keeping the detail change.

```text
Have Ada salute.
Retarget Ada’s motion to Ivo.
Retarget Ada’s motion to Sol.
```

![Godot motion review showing two fitted salutes](measurements/05F-salute.webp)

The interactive vase behind the performers gives you a separate check in **Play**. Approach it, aim and press **E**. The Echo goal completes. You can run the original scene directly with `godot --main-pack builds/First-Light.pck`.

## Use the same tools in any genre

Begin from an empty sky. Paste this block in **English** and choose **Preview**. Once applied, select Ada and use `Set their body width to 110%.` to modify just that performer.

```text
Add an actor named Ada at (-1, 0).
Rig Ada as a tall traveler.
Attach a gold lantern to Ada’s left hand.
Have Ada wave with her right hand.
Add an actor named Ivo at (1, 0).
Rig Ivo as a compact mechanic.
Retarget Ada’s motion to Ivo.
Give Ivo simple detail.
```

The next examples are individual edits. Select an actor to use `it` or `their` in place of a name. Preview and apply related edits as a batch. Use a complete ID such as `actors.ada` if names overlap.

| English request | What it controls |
| --- | --- |
| `Set Ada's body width to 118%.` | 80–125% of the chosen profile's width. |
| `Set Ada's leg length to 96%.` | 90–110% of that profile's leg length. The torso compensates so height stays fixed. |
| `Set Ada's rig height to 1.76 meters.` | Overall target height, 1.45–2.10 m. Boots and headwear can extend past this nominal height. |
| `Give Ada full detail.` | Choose full or simple geometry. Both use the same 17 bones, motion and gameplay collider. |
| `Have Ada point with her left hand.` | Wave, point, salute or bow. Right hand by default. Bow uses both arms. Each motion loops. |
| `Set Ada's motion hand to left.` | Change the active arm for a one-handed motion. |
| `Set Ada's motion strength to 80%.` | Mix 25–100% of the gesture over the current pose. Lower strength can stop short of a target. |
| `Set Ada's motion speed to 1.25x.` | 0.25–3×. At normal speed, each cycle lasts 2.5 seconds. |
| `Copy the motion from Ada to Ivo.` | Copy the gesture and its settings. Ivo keeps his own rig dimensions, accessories, movement and dialogue. |
| `Attach a red baton to Ivo's right hand.` | Batons and lanterns fit either hand. A new item replaces the existing one. |
| `Attach a blue hat to Ada's head.` | Fit headwear to the head bone. |
| `Attach a brown pack to Ada's back.` | Mount a pack on the spine. |
| `Set Ada's accessory color to #34c4a8.` | Repurpose the current accessory. New items default to gold if the color is omitted. |
| `Remove Ada's accessory.` | Free the attachment slot. A hand reaching for a prop must be free. |
| `Clear Ada's motion.` | Remove the gesture, retaining locomotion and dialogue reactions. |
| `Reset Ada's leg length.` | Remove an override. Body width and detail can also be reset separately. |

### Review without changing the world

Enter a view command alone in **English** or **Brief**. Try `Preview rig Ada.`, `Compare Ada and Ivo from the side.` or `Compare Ada, Ivo and Sol in orbit.` You can also select a rig and choose **Review motion**. The view compares one to three actors on isolated stages at the same scale. Pause with **Space** and close with **Esc**. The camera can orbit a paused pose. Review speed changes only the preview clock. Change an actor's motion speed in English to save it in the game.

The review omits terrain and other objects. Verify foot placement and reaching in the original scene. In play, a guarded stance fades the gesture out, and reaching takes priority on the specified arm. Accessories follow their bones. They are decorative geometry with no inventory, lighting, collision or gameplay behavior. They can intersect the body during large gestures. Use **Orbit** to check the silhouette and try the other hand.

### Check geometry before saving

`Show triangle budgets.` opens an overview of the whole project. The selected zone appears first. Follow one of the ten largest models to inspect it, then try a smaller mesh. In a project with many zones, select another zone to bring it to the top.

| Request | Effect |
| --- | --- |
| `Set the triangle budget for Main to 50,000.` | Limit the sum of authored models in Main. |
| `Cap Main at 40000 triangles.` | Change the limit. Valid limits are whole numbers from 1 to 1,000,000,000. |
| `Set the triangle limit to 25000.` | Use the zone of the selection when the command starts, or the starting zone if none is selected. |
| `Remove the triangle budget from Main.` | Stop enforcing a limit for Main. |

Every actor, enemy and prop counts once per placement, even if they share a mesh. Buildings include the roof. Clothing and attached items count. For a distance-dependent prop the budget takes the highest detail band. Generated landscape, effects, contact shadows, invisible collision shapes and alternate detail levels are excluded. These are design limits for starting zones. They do not predict the number of triangles drawn by a particular camera, memory consumption, draw calls or device performance.

| First Light | Original | After simplifying Ivo |
| --- | ---: | ---: |
| Ada with lantern | 4,844 | 4,844 |
| Ivo with baton | 4,412 | 1,856 |
| Sol with pack | 4,544 | 4,544 |
| Receiver | 864 | 864 |
| Whole zone | **14,664** | **12,108** |

A full English batch is checked after all changes. If an edit exceeds a limit, the existing revision stays intact. In focused editing, a change inside a capped zone may read additional object pages to count that zone. The cache stays bounded. Publication verifies the budgets against the actual page contents. Editing limits, actors or multiple records requires the full editor.

## How motion transfer works

A gesture stores its clip, hand, speed, amount and source body, height, width and leg multiplier. The recipient bakes its own 41-key animation, deriving joint angles from the source pose and measured target arm lengths. A salute uses a head landmark. A wave or point transfers reach relative to arm length. A copy is independent of the original actor, even if the source is later removed. No clip depends on an external script path.

The local **Rigging** specialist can propose fit, detail and accessory edits for a selected actor. The [recorded live tests](../tests/rig_specialist_test.gd) cover four single-purpose requests. Use English or Brief for motion transfer between actors and the editor view commands. Local model files are optional and supplied separately.

The supported scope is Grove's built-in humanoid skeleton, one attached item and one additional looping upper-body gesture per actor. Imported GLBs remain static. Automatic rigging of arbitrary meshes, simultaneous wearables, precise mesh-surface contacts and phoneme timing are outside this test. See the [Soundhouse trial](MODELING_TRIAL.md) to try the workflow with a building and interactive prop, [base rig controls](RIG.md), [hand and foot contacts](IK.md) and [verification](TESTING.md).
