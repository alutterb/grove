# Outfit and animate an actor

Use **English** with one instruction per line, or paste the block into **Brief** on an empty sky. Select **Preview** and check the proposed appearance before choosing **Apply**. Walk away from Ada in Play to let her start patrolling.

```grove
Disable combat, inventory, journal and progression.
Add an actor named Ada at (2, 3).
Rig Ada as a tall traveler.
Set Ada's rig height to 1.84 meters.
Set Ada's hair color to #6b2a35.
Set Ada's skin color to #bb765a.
Give Ada a brisk gait.
Give Ada a lively gesture.
Give Ada a neutral stance.
Color Ada teal.
Make Ada patrol (0, 1) and (3, 1).
Add an actor named Ivo at (-2, 3).
Rig Ivo as a compact pilot.
Give Ivo a guarded stance.
```

Select Ada and try `Rig it as a compact mechanic.` The height override, hair, skin, coat color, patrol and dialogue stay intact. `Clear their rig height.` lets the new body determine height again. `Remove Ada's rig.` restores the earlier Grove character renderer without deleting the actor.

Try `Make Ada look curious at 60 percent.` and `Make Ivo look worried.` in **English**. Each expression persists while the actor walks, talks or waits. A line can temporarily override it. Expressions require a rig. Clear an actor’s expression and any expression on a line they can speak before removing the rig.

See [motion transfer and comparison](MOTION.md) for the controls for body width, leg length, mesh detail, carried items and reusable gestures.

## Appearance and movement

| Instruction | Effect |
| --- | --- |
| `Rig Ada as a traveler` | Outfit choices are traveler, mechanic and pilot. Leave the body unspecified to preserve its existing setting. |
| `Give Ada a compact body` | Changes proportions. Default adult heights are compact 1.58 m, regular 1.80 m and tall 1.94 m. |
| `Set Ada's rig height to 1.78 meters` | Explicit height from 1.45 through 2.10 m. The torso and leg lengths adapt to the body profile. |
| `Set Ada's hair color to brown` | Use a Grove color name or six-digit hex value. Skin color uses the same command. Defaults come from the actor name. Set both explicitly for consistent colors after a rename. |
| `Color Ada teal` | Changes the coat and coordinated trim. |
| `Give Ada a measured gait` | Choose measured, steady or brisk. At the same movement speed, measured takes longer steps and brisk takes shorter steps. Change [movement speed](LIVING.md) separately. |
| `Set Ada's gesture to reserved` | Choose reserved, relaxed or lively. Affects arm and head movement during dialogue. |
| `Give Ada a guarded stance` | Raise both hands defensively. Neutral returns to the usual posture. Nearby player attacks briefly trigger a guard pose during combat. Talking takes priority. |
| `Set Ada’s expression to happy at 75 percent` | Choose neutral, happy, sad, angry, surprised, worried or curious. Intensity runs from 0% to 100%. |
| `Clear Ada’s expression` | Return to the default neutral face. A line can still supply its own expression. |
| `Reset Ada's hair color` | Restores the default for that field. Height, skin, gait, stance and gesture can also be reset individually. |

The optional `rig` object on an actor accepts `style`, `body`, `height`, `skin`, `hair`, `gait`, `gesture`, `stance`, `feet`, `reach`, `width`, `leg_ratio`, `detail`, `accessory` and `motion`. See [hand and foot placement](IK.md) for actor-to-prop contacts and slope controls. Stored skin and hair colors use `#rrggbb`. An empty object selects the regular traveler with steady gait, relaxed gesture and neutral stance. The actor's ordinary `color` field supplies the coat color.

## Direct the face

The optional `expression` field belongs to the actor or dialogue line, alongside fields such as `rig` or `speaker`. Its `mood` names an expression and its optional `intensity` is a number from 0 to 1. A line with a neutral expression suppresses the actor’s usual mood. Clearing that line’s expression lets the actor’s mood show through again. A line with alternate speakers requires a rig for every possible speaker if the line specifies an expression.

For a ready-made conversation, [preview the sample](BRIEFS.md#preview-a-sample-brief) using the [Night Signal brief](../examples/night_signal.brief.txt). After applying the example, enter `Review performance for Signal.` in **English** and preview the line. The [performance guide](PERFORMANCE.md) shows how to inspect the face at a particular moment. The [Sun Archive trial](PERFORMANCE_TRIAL.md) combines acting direction with different bodies, movements and attachments.

## What the runtime does

Each rig has a 17-bone Godot `Skeleton3D`. Two skinned meshes share its bind poses. One contains the body, eyes and jaw. The second uses 17 blend shapes to move the brows, cheeks, lips, teeth and tongue. Grove redistributes the original facial triangles between those surfaces, so an existing triangle budget stays valid. The extra surface and its blend shapes have a separate rendering and memory cost. An optional rigid accessory follows a named bone.

Idle, walk, talk, turn and guard clips use shared bone names. Grove samples local rotations and rescales the pelvis trajectory to the actor’s leg length. Separate caches hold up to 24 recent outfit combinations and 24 face meshes. Matching characters can share geometry while retaining independent poses. A blink changes eye opening even during a spoken line.

The walking clip solves a two-segment leg on a flat plane. Stride phase follows movement distance. Enable foot placement to plant the feet on static surfaces, including low steps and slopes. A reach can keep one hand on a nearby prop during speech. The performance trial measures starts, stops and gentle turns on a flat floor. Sharp pivots, moving supports and arbitrary imported skeletons remain outside that trial. The character keeps Grove’s shared movement collider when its height changes.

[Voice preparation](SPEECH.md) can generate [timed phoneme cues](ALIGNMENT.md). Nine mouth shapes control width, opening, projection, lip compression, tongue and tooth visibility. Expressions affect the brows, cheeks, eye opening and mouth corners. Rounded vowels reduce the corner stretch of a smile. Selecting another speaker releases the previous line’s facial pose.

## Verify the rig

From the project directory, run the following commands.

```sh
python3 tools/verify.py --only rig_test
python3 tools/verify.py --only face_rig_test
python3 tools/verify.py --only performance_trial_test
```

The face test samples the actual vertices after Godot mixes the blend shapes. It covers 378 combinations of nine mouth shapes, seven expressions, three bodies and two detail levels. Run it with a desktop display to compare rendered pixels for smiling, speaking, closing the lips and returning to neutral.

```sh
godot --audio-driver Dummy --rendering-method gl_compatibility --resolution 480x300 --fixed-fps 60 --script tests/face_rig_test.gd
```
