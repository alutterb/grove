# Sun Archive performance trial

Two curators share a short conversation. Refit both, change their props and direct each delivery while keeping their lines, voices and choices intact. Combat, inventory, journal and progression stay disabled.

## Direct the scene in English

Start a blank project. Paste [Sun Archive](../examples/sun_archive.brief.txt) into **Brief**, append the following direction, then preview and apply.

```grove
Enable foot placement for Mina. Enable foot placement for Otis.
Make Mina look curious. Make Otis look sad at 50 percent.
Give Welcome a happy expression at 80 percent.
Give Hint a worried expression. Give Clue a surprised expression.
```

Apply each of the next three changes in sequence. Play after each one. Speak to Mina and ask for a hint before she finishes. Watch her return to her usual expression when Otis starts speaking. End the conversation, speak to Mina again and ask about the blue bottle. The second choice switches her delivery while keeping the same speaker.

```grove
Rig Mina as a compact pilot. Give Mina a measured gait. Give Mina full detail.
Attach a teal lantern to Mina's left hand.
Rig Otis as a tall mechanic. Give Otis a brisk gait. Give Otis simple detail.
Attach a gold baton to Otis's right hand.
```

```grove
Rig Mina as a tall traveler. Give Mina a steady gait. Give Mina full detail.
Attach a blue hat to Mina's head.
Rig Otis as a regular pilot. Give Otis a measured gait. Give Otis simple detail.
Attach a brown pack to Otis's back.
```

```grove
Rig Mina as a regular mechanic. Give Mina a brisk gait. Give Mina full detail.
Attach a gold baton to Mina's left hand.
Rig Otis as a compact traveler. Give Otis a steady gait. Give Otis simple detail.
Attach a red lantern to Otis's right hand.
```

## Reproduce the measurements

Run from the Godot project directory with the three shipped voice recordings and their matching timing files. The trial compiles the edits above, compares all six fittings side by side on a fixed route, then plays the first fitting through the game with keyboard input. The curators stay at their exhibits in the authored scene. The automated rehearsal supplies movement so each skeleton follows exactly the same course.

```sh
godot --headless --fixed-fps 60 --script tests/performance_trial_test.gd
```

[The trial](../tests/performance_trial_test.gd) prints a `PERFORMANCE_TRIAL` JSON record and exits nonzero on a failed check. For an isolated run use `python3 tools/verify.py --only performance_trial_test`. No speech synthesis or network access is needed.

Godot 4.8 recorded 96 passing checks across 4,824 poses. Each fitting covered 10.29 m with seven starts at walking speeds of 0.70, 1.12 and 1.65 m/s. The route includes straight and curved starts, steady turns at 0.36 rad/s, stops, guarded listening and idle poses.

| Check | Acceptance | Observed |
| --- | --- | --- |
| Planted heel and toe displacement | At most 1 mm from first contact | 0.3102 mm starting, 0.3858 mm straight, 0.3298 mm turning, 0.4619 mm stopping or still |
| Floor contact | At least one planted shoe every frame, at most 1 mm penetration | 246 contact intervals, zero unsupported frames or measured penetration |
| Props | Correct fitted socket and offset, position error under 0.01 mm and basis vector error under 0.00001 | Zero measured displacement or rotation error at all four sockets |
| Speech track | Correct sound at midpoint and half a sample inside both edges of every cue, final sample matches recording | 147 cues across three 16 kHz recordings, all nine mouth shapes |
| Mouth and expression | Absolute error under 0.00001 in jaw width, normalized opening, aperture and mood weights | Maximum below 0.00000006 |
| Live playback | Two distinct non-rest mouth shapes in each of four playback segments | Eight matches across Welcome, Hint, reloaded Hint and Clue |

The shoe markers come from opposite ends of the skinned sole. A contact starts when both are within 1 mm of the flat floor and ends when either lifts above that band. Drift is the larger horizontal displacement of those two points from their original world positions over that entire contact. The movement code keeps one foot planted while the other steps during starts and stops. The test measures the resulting geometry independently of gait phase.

The live checks compare the active face when the audio clock brackets a stable sound, check the listener at rest and interrupt playback before each recording ends. The separate deterministic pass samples the entire timeline at 60 Hz including blends and pauses. These checks establish agreement with the supplied timing files. Human review is still needed to judge the alignment against a recording by ear and the quality of the performance.

The results cover Grove's built-in humanoids with foot placement enabled and one supported rigid prop per actor. The test changes fittings between edits. It does not cover changing body proportions mid-step, abrupt pivots, teleportation, running, stairs, moving floors, arbitrary imported rigs or collisions between props and clothing.
