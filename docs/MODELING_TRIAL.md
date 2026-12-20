# Soundhouse · a playable modeling trial

A visitor sets a tuning instrument, speaks to its conductor and activates a gallery. Set up the scene in a new empty sky, then change the building, character and instrument independently. This example uses navigation and a three-step interaction with combat, inventory, journal and progression switched off. It leaves the default project empty.

## Build the installation

Paste this into **Brief** or **English**, preview and apply.

```grove
Disable combat, inventory, journal and progression.
Enable navigation.
Set clearance to 0.4 meters.
Start in Main at (0, 7).
Build a gallery named Soundhouse at (0, 0).
Resize Soundhouse to 12 by 8 meters.
Give Soundhouse front and back doors.
Add a partition across Soundhouse.
Set the doorway width of Soundhouse to 2.4 meters.
Add a teal fluted column named Tuner at (3, -1.6).
Set the mesh size of Tuner to (1, 1.6, 0.9).
Add an actor named Sela at (3, -2.5).
Rig Sela as a compact mechanic.
Attach a gold baton to Sela's left hand.
Have Sela wave with her left hand.
Have Sela reach for Tuner with the right hand at 1.2 meters.
Add a line named Resonance for Sela: "Listen for two notes in the same breath."
Add a choice "I hear them" to Resonance.
Add a goal named Duet: use Tuner then talk to Sela then use Soundhouse.
When Duet is complete set harmonized true.
```

In Play, walk straight through the front door and the opening in the partition. Stop in the second room with the Tuner on your right. Aim at it and press **E**, step a little farther and face Sela, then press **E** and **1**. Turn toward the center of the gallery and press **E** on Soundhouse. Completing the sequence sets `harmonized`. Leave through the back door.

## Revise each selection in English

Select **Soundhouse**. Enlarge the room and entrances. Preview and apply before changing selections.

```grove
Resize it to 14 by 10 meters.
Set the doorway width of it to 4 meters.
Set the building style of it to workshop.
Paint the trim of it blue.
```

Select **Sela**. Change the body while retaining the wave, baton and right-hand reach.

```grove
Rig it as a tall traveler.
Set their body width to 112%.
Set their leg length to 97%.
Give it simple detail.
```

Select **Tuner**. Change the silhouette, depth and triangle count, then play again.

```grove
Set the profile of it to (0.45, 0), (1, 0.55), (0.85, 0.9), (0.4, 1).
Resize it to 2 by 1.8 by 0.98 meters.
Give it 48 sides.
Twist it by 135 degrees.
```

## Repeat the checks

From the Grove project directory, run `python3 tools/verify.py --only modeling_trial_test`. The [test](../tests/modeling_trial_test.gd) compiles the original description through both offline modes. It edits one selected record at a time, checks incoming links, rejects deletions that would break the sequence and writes both versions to temporary world files. Neither version replaces your project.

After each reload, the test checks navigation and casts physics rays through the doorways, into walls, across the instrument and toward Sela. A 1.4 m offset line becomes passable at the widened front entrance. The instrument’s expanded footprint blocks a previously clear line. The test walks the player from z = 7 m to z = −7 m with the forward key, aims the camera and uses **E** and **1** in the ordinary game loop.

| Measurement in the headless Godot 4.8 run | Original | Revised |
| --- | ---: | ---: |
| Actor triangles, including the baton | 4,414 | 1,930 |
| Tuner triangles | 642 | 1,346 |
| Front wall outer face, z | 4.12 m | 5.12 m |
| Tuner contact face, z | −2.05 m | −2.09 m |
| Greatest left wrist distance from its starting pose | 0.817 m | 0.916 m |
| Maximum socket position error | <1 mm | <1 mm |
| Maximum right fingertip error relative to the box collider | <1 mm | <1 mm |

This trial counts all triangles under each live model, including the two-triangle contact shadow. The design budget excludes that shadow.

The attachment checks cover 150 fixed physics ticks at 60 Hz per version, one complete wave before the player approaches. They compare the baton transform with the hand bone and independently reconstruct the right fingertip’s target from the fitted shoulder span and instrument dimensions. Grove uses a box for the instrument and a shared movement capsule for Sela. Contact against a box can leave a visible gap at the narrow part of a carved profile. The trial covers these authored dimensions and the built-in humanoid rig. It does not measure arbitrary imported skeletons, surface-accurate hand contact, the success rate of free-form prompts or target-device frame rates.
