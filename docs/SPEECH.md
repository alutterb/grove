# Voices and conversations

Speech is optional. Dialogue, conditions, actions and subtitles work independently of voice settings. A scene can use several speakers with combat, inventory, progression and the journal switched off.

## Try a conversation

From an empty world, choose **Brief**, preview the paragraph below, then apply it.

```grove
Disable combat, inventory, journal and progression.
Add an actor named Ada at (-1, 4). Add an actor named Sol at (1, 4).
Rig Ada as a traveler. Rig Sol as a tall pilot.
Give Ada a bright voice. Set Ada's speaking speed to 1.1.
Set Ada's voice pitch to 0.95. Set Ada's voice volume to -3 dB.
Give Sol a deep voice.
Add a line named Welcome for Ada: "The river rose overnight."
Add a line named Reply for Sol: "We can wait or find another crossing."
Add a line named Return for Ada: "Follow the road east."
Add a choice "Ask Sol" to Welcome if ready is false then set ready true -> Reply.
Add a choice "Which way?" to Welcome if ready is true -> Return.
Add a choice "Thanks" to Reply.
```

Choose **Project → Prepare voices**. You can audition an actor in the inspector. **Play** also attempts preparation. Face Ada, press **E**, then choose **Ask Sol**. Sol takes over immediately. Press **Esc**, start the conversation with Ada again and choose **Which way?**. The first choice changed a saved flag that determines the next available response.

To revise just the greeting, use `Make Ada say "A road washed out at dawn."` and prepare the voices again. A recording is reused whenever the script, profile, pitch and speaking rate match. A volume edit takes effect the next time the recording plays.

## Direct one line

After applying the conversation above, paste these three lines in **English**.

```grove
Make Ada look curious at 55 percent.
Give Welcome a worried expression at 80 percent.
Give Reply a surprised expression.
```

Preview and apply. Enter `Review performance for Welcome.` as a separate command. Pause on the first word and move the playhead across the phrase. In **Play**, choose **Ask Sol** while Ada is still speaking. Her worried expression should yield to her usual curiosity as Sol takes over. When Ada delivers the line named Return, she uses her usual expression because that line has no override.

The [performance guide](PERFORMANCE.md) covers close-up review and editing. The [Sun Archive performance trial](PERFORMANCE_TRIAL.md) tests an interrupted conversation while changing the actors’ proportions, props and delivery.

## English controls

| Request | Result |
| --- | --- |
| `Give Ada a warm voice` | Choose `bright`, `calm`, `deep`, `warm` or `clear`. These use Flite's `slt`, `awb`, `rms`, `kal16` and `kal` voices respectively. |
| `Set Ada's speaking speed to 1.1` | Multiplier from 0.65 to 1.5, default 1. |
| `Set Ada's voice pitch to 0.95` | Multiplier from 0.75 to 1.35, default 1. Speed is adjusted separately. |
| `Set Ada's voice volume to -3 dB` | Gain from −24 to +6 dB, default 0. Positive gain can clip. |
| `Assign the speaker of Reply to Ada` | Reassign an existing dialogue line. The conversation entry points and choices stay the same. |
| `Remove Ada's voice` | Return Ada to subtitles only. |

Use one command per line in **English** or sentences in **Brief**. Numeric edits create a warm profile if no voice exists. The project’s theme voice guides writing style. Actor voice profiles determine the audio. A spoken dialogue line needs an explicit actor as speaker. Props, choices and lines with no named speaker stay silent.

## Audio setup and delivery

The editor uses a local `ffmpeg` executable with its `flite` filter to generate new English dialogue. Install a build containing that filter, put it on the executable search path visible to Godot and restart the editor. Run `ffmpeg -hide_banner -filters` to check for `flite`. No API key or network call is involved. These are synthetic voices designed for prototyping. Pronunciation of unusual names and non-English words can vary.

Preparing phoneme timing for new audio also uses `python3` and the Flite shared libraries. A working FFmpeg filter alone does not guarantee that Python can load those libraries. The preparation report counts clips with and without timing. See [how alignment works](ALIGNMENT.md) for the exact dependencies and measured timing accuracy. The bundled recordings and timing files can play without the authoring tools.

Preparing a new recording writes a temporary script under Godot's local user data folder, invokes FFmpeg with a fixed filter and removes the temporary files after rendering. Completed clips remain under `user://grove_speech/` across sessions. They contain speech from the script, so treat them as project content. You can clear that folder to force regeneration of local recordings. Keep any original project recordings under `res://voice/` with the project.

**Build playable pack** includes the distinct recordings used by the current dialogue records, including alternate branches. Each available `.gphones` timing file accompanies its matching `.gvoice` audio file. Grove verifies the synthesis key and audio checksum before using a timing track. Keep the two files together when distributing project recordings. A missing or invalid recording leaves the subtitle readable during play. Export stops with a diagnostic if a requested recording cannot be generated. Remove the actor voice to intentionally ship a silent version.

## Runtime behavior and tests

- Mono PCM uses 16-bit samples at 16 kHz. Each clip has a versioned key and a SHA-256 audio checksum. The limits are 120 seconds per clip and 256 MiB of unique recordings and timing data per design.
- The dialogue bar and lip movements follow audio playback time. Each phoneme ends at a sample in the final recording. Grove blends toward the next mouth shape for at most 35 ms and shortens that lead to at most 7 ms for closed lips. Pauses return the mouth to rest.
- If a timing file is missing or invalid, the rig can still move its jaw using a 40 ms window of audio energy. This fallback cannot distinguish consonants from vowels. A silent line can retain an expression with the jaw at rest. Unrigged actors use the standard talk animation.
- Changing the actor’s expression, a line’s expression, playback volume or subtitle translation reuses the same recording and timing data. Translating subtitles does not synthesize speech in another language. A change to the spoken source text, voice profile, speed or pitch selects a different recording.
- Selecting a response or leaving a dialogue immediately interrupts the active line. Waiting for audio to finish keeps the subtitle and choices visible. Loading a save made during a conversation restarts the saved line from its beginning.
- For project distribution, `Bake.seed(world)` in `addons/grove/bake.gd` copies the current recordings and available timing tracks into `res://voice/`. The editor's normal preparation writes just the local cache. Existing project clips take priority.
- Run `python3 tools/verify.py --only speech_test` to exercise authoring, a two-person branching scene, audio timing, jaw motion, interruption, a reload and packed playback. The synthesis portion reports a skip on hosts without FFmpeg Flite.
- Run `python3 tools/verify.py --only phonemes_test` to check cue integrity, playback and fallback behavior. Use `python3 tools/verify.py --only performance_studio_test` to exercise the line review controls.
