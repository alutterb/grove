# Direct a face and review a spoken line

Give a rigged actor a usual expression, then change it for one line. Grove combines that direction with the mouth movement of the recording. A line can also carry an expression with subtitles alone.

Open **Grove** in Godot 4.8, or run `studio.tscn` with **F6**. If the focused object editor is active, enter `Use full editing.` **English** and **Brief** work offline without a model or account.

## Hear a change before saving it

1. Choose **Project → Voice study · Night Signal**. This opens a replacement preview. Export any world you want to keep before applying the sample.
2. Select **Review performance** in the preview. Choose **Mira / Signal**, then **Compare with neutral** while she says “Three bells, then a whistle.” Her worried look disappears while her lips keep forming the same sounds. Select **Restore direction**.
3. Choose **Mira / Signal / Morning** to hear the conditional version without playing through the scene. Switch the subtitle language to **es**. The words on screen change while the original English recording and mouth timing stay together.
4. Choose **Done**. **Discard** keeps the previous world. To continue the exercise, choose **Apply** instead.

The [Night Signal brief](../examples/night_signal.brief.txt) contains the whole scene, including its voices, choices, alternate line and translations. You can use the same directions in any project with a [rigged actor](RIG.md).

## Change a single delivery

In **English**, enter `Review performance for Signal.` by itself and press **Preview**. This opens the review without proposing an edit. You can also use **Project → Review performance**, or select a rigged speaker or a line and follow **Review performance** in its details.

Choose **Direct this line in English**. Grove selects the dialogue entry and fills in an example. Replace it with `Give Signal a curious expression at 40 percent.` Choose **Preview → Review performance** to hear the same recording with the new expression. Choose **Done → Apply** to keep the change or **Done → Discard** to abandon it. While a preview is pending, finish that decision before starting another edit.

| To do this | Enter in English |
| --- | --- |
| Set an actor’s usual look | `Make Mira look curious at 55 percent.` |
| Direct the selected actor | `Give this actor a sad expression.` |
| Override the speaker for one line | `Give Signal a worried expression.` |
| Soften an existing expression | `Set Signal’s expression intensity to 40 percent.` |
| Suppress the usual look for one line | `Set Signal’s expression to neutral.` |
| Return to the speaker’s usual look | `Clear Signal’s expression.` |
| Remove an actor’s usual look | `Clear Mira’s expression.` |

Choose **neutral**, **happy**, **sad**, **angry**, **surprised**, **worried** or **curious**. A new direction defaults to 100%. Use a percentage or a fraction from 0 to 1. For example, `0.4` means 40%. Setting intensity alone requires an existing expression. At zero the expression has no visible effect, but the mouth still follows speech.

Use one instruction per line in **English**. In **Brief** you can combine sentences such as `Rig Mira as a regular pilot. Give Mira a bright voice. Make Mira look curious.` Create the dialogue entry before directing it. If names collide, use `actors.mira` or `dialogue.signal`. For a model-assisted edit, select an actor or line and choose the **Acting** specialist in **Local LLM** or **External**, or start the prompt with `@acting`. Its edit is limited to the selection’s expression.

## Inspect a sound

| Control | What to check |
| --- | --- |
| **Front**, **Three-quarter**, **Profile** | Compare the brow, lip corners and lip rounding from different angles. |
| **Space**, **Restart** | Pause or resume, or replay from the start. |
| Click or drag on the waveform | Inspect the face at a particular time. |
| **Left arrow**, **Right arrow** | Step through timed sounds. Compare the sound label with the mouth shape and lip opening. |
| **Playback** | Slow the review to 0.75× or 0.5×. This also lowers the pitch during review. |
| **Esc** or **Done** | Return to Studio. Review controls leave the project unchanged. |

For a quick check, choose **Home** and find the **M** in “Moon.” Look for **M / Closed** followed by **UW / Pucker**. Switch to **Profile** and step between the sounds. Grove blends neighboring mouth shapes, so the transition can begin before the sound boundary.

## Check the handoff in play

With the original **Night Signal** applied, press **Play**. Face Mira, press **E** and choose **Which way?** before she finishes. Her recording stops, her curious look returns and Bruno answers with surprise. Choose **Flash the beacon.** to see Mira smile. Choose **Bring them in.** and talk to Mira again to hear **Morning**.

A line’s direction lasts while that line is displayed, even after its audio ends. It follows the actual speaker across all conditional versions. Every possible speaker must have a Grove rig to use a line expression. Separate dialogue entries let you direct two versions differently. Clearing the line restores inheritance from the actor. An actor with no direction defaults to neutral.

## Prepare voices and diagnose missing movement

Review prepares the selected take. Use **Project → Prepare voices** to check the whole project before building a playable pack. Changing an expression or translating subtitles reuses the recording. Changing source words, voice, pitch or speed can require a new recording and timing track.

- **Timed sounds** indicate that Grove has a matching track for the recording. Prepared games play these files offline.
- **Volume only** means the jaw follows loudness. Check Python 3 and the Flite shared libraries, then prepare voices again to recover individual mouth shapes.
- **No recording** means there is no speech to drive the mouth. Assign a voice such as `Give Mira a bright voice.` If rendering fails, check that FFmpeg includes the Flite filter. Expressions still work with subtitles.

Automatic timing covers Grove’s synthesized English voices. It does not align arbitrary recordings or generate translated speech. See [Speech timing in Grove](ALIGNMENT.md) for dependencies, timing accuracy and fallback behavior. For a second exercise combining facial direction, body motion and prop changes, try the [Sun Archive performance trial](PERFORMANCE_TRIAL.md).
