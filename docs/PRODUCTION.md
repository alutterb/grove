# Create and revise a scene

In **Grove**, start on an empty sky. Select **Brief** for a paragraph, **English** for one command per line, or **+ Object** to place a placeholder. **Preview** lets you examine the proposed changes before saving. **Apply** commits them together. **Discard** leaves the existing world intact. Use **Undo** to reverse an applied revision.

## Build a small sound puzzle

Paste this into **Brief** on an empty sky. It uses two characters and a material change. You can leave the speech commands out and play with subtitles.

```text
Disable combat, inventory, journal and progression.
Set the style of Main to oasis. Start in Main at (0, 6).
Add an actor named Mina at (-1.35, 2.7). Rig Mina as a regular pilot.
Give Mina a bright voice. Set Mina's speaking speed to 0.94.
Add an actor named Otis at (1.45, 2.7). Rig Otis as a tall mechanic. Give Otis a deep voice.
Add a fluted vase named Vessel at (0, 0). Finish Vessel with weathered copper.
Twist Vessel by 36 degrees. When listening is true finish Vessel with polished jade marble.
Add a line named Welcome for Mina: "Our friends sent a song across the sea. Can you find where we keep it?"
Add a line named Hint for Otis: "Look for the twisted vase. The copper turns green where the waves touched it."
Add a choice "Give me a hint" to Welcome then set listening true -> Hint.
Add a choice "I hear it now." to Hint then set listening true.
Make Vessel say "A chorus rises from the green copper."
Require listening is true for Vessel. To finish, use Vessel.
```

In the preview, open **Assets and builds** to inspect the proposed geometry, materials and actors. After applying, select Mina and try **Walk**, **Talk** and **Guard**. In **Play**, approach Mina, press **E**, choose the first reply and listen to Otis. Finish by using the vase. Try saving with **F5** while Otis speaks and restoring with **F9**. His line restarts and the material stays green.

The longer [Sun Archive](../examples/sun_archive.brief.txt) example includes an original armillary sphere, additional vessels and a second clue. Its three recordings ship in `voice/`. Use **Project → Prepare voices** after adding or changing a line, profile, pitch or speaking rate. New audio needs [FFmpeg with Flite](SPEECH.md). The game can display subtitles if speech is unavailable. Export of a voiced game requires every referenced clip.

## Change one thing at a time

Paste the examples individually in **English** after applying the corresponding world. The links list the supported words, ranges and defaults.

| Goal | Example | What to inspect |
| --- | --- | --- |
| [Change a silhouette](FORGE.md) | `Give Vessel 12 flutes` | Select Vessel to see its triangle count and size. |
| [Budget texture streaming](TEXTURE_STREAMING.md) | `Set the texture budget to 2 MiB.` | Enter `Show texture atlas.` to inspect sharing, then `Show texture stats.` to add a live monitor in Play. |
| [Adjust a finish](FINISH.md) | `When listening is true set Vessel's UV scale to 2` | Check the switched finish in play. Inspect albedo, normals, roughness, metal and occlusion on the base material. |
| [Direct a performance](RIG.md) | `Give Otis a lively gesture` | Select Otis and preview **Talk**. |
| [Tune a voice](SPEECH.md) | `Set Mina's voice pitch to 1.1` | Prepare the new line, then click the play icon beside the text. |
| [Edit a preset](BUILDS.md) | `Set each level to 75 XP` | In Relay Arena, check how much XP remains after collecting Arc. |
| [Set enemy behavior](TACTICS.md) | `Set Scout's field of view to 90 degrees` | In Relay Arena, approach from the side to test detection. |

For a static model of your own, select an eligible ordinary prop, choose **Import GLB on selection…**, select a local file and supply its credit. Review the bounds, source fingerprint and triangles. The selection and attribution are explicit file operations. A model prompt cannot open an arbitrary path. Grove supports a limited static GLB subset with one box collider. Character animation uses Grove’s built-in family of skinned bodies.

## Design different play styles

[Preview Relay Arena](BRIEFS.md#preview-a-sample-brief) using the [arena brief](../examples/relay_arena.brief.txt). Compare Pilot’s damage with Warden’s armor, then redistribute points and test again. **Check routes** considers preset builds. Run physical encounters yourself to check lines of sight, obstacles, actual shots and custom allocations. For a peaceful setting, the [skill gate example](BUILDS.md) uses progression without combat, inventory or a journal.

With a [local bridge and models](MODELS.md), **AI team** can target two specialists in one review. On Sun Archive, try the following lines together.

```text
@surfaces props.vessel: Set the roughness of this surface to 0.35.
@voices actors.mina: Please set the pitch of this voice to 1.1.
```

Offline English works with documented phrasing. Free-form model requests can fail or miss details. Review the changed fields before applying. **Project → Build playable pack…** exports the applied design, required runtime and used speech clips. It excludes the authoring tools, specialist configuration and unused recordings. Run the pack with Godot 4.8.
