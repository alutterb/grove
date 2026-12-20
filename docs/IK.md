# Place a hand on a prop and feet on uneven ground

Start in an empty scene. Paste the following into **English** or **Brief**, preview the changes, then apply. The actor should rest one foot on the small step and reach toward the console. Select Ada and preview **Talk**. In Play, face Ada and interact to see the same contacts during dialogue.

```grove
Disable combat, journal, progression and inventory.
Start in Main at (-3, 1.8).
Add a console named Dial at (0, 0.92).
Add a box named Step at (0.105, 0).
Scale Step to 0.18.
Add an actor named Ada at (0, 0).
Add a line named Hello for Ada: "The needle shows the current pressure."
Add a choice "Thanks" to Hello.
Rig Ada as a regular traveler.
Give Ada a lively gesture.
Enable foot placement for Ada.
Have Ada reach for Dial with the right hand at 1.15 meters.
```

## Revise one actor

| Instruction | Result |
| --- | --- |
| `Have Ada reach for Dial` | Use the right hand at a requested height of 1.15 m. |
| `Make it touch Dial with its left hand at 1.1 m` | Replace the selected actor's target, hand and height. |
| `Stop Ada reaching` | Release the hand and remove the reference to Dial. |
| `Enable foot placement for Ada` | Fit each leg to the ground independently. |
| `Disable foot placement for Ada` | Restore clip-driven legs while retaining other rig settings. |

Each option is independent. Enabling either on an actor without a [Grove rig](RIG.md) gives that actor the default rig. The fields are stored on the actor and can be edited alongside gait, dialogue and appearance. Removing the whole rig clears both settings.

```json
{
  "rig": {
    "feet": true,
    "reach": { "prop": "dial", "hand": "right", "height": 1.15 }
  }
}
```

## What makes a reachable target

Place the prop in front of the actor. An actor with zero yaw faces positive Z. Start with the nearest face about 0.45 m away. A regular rig reaches about 0.69 m from shoulder to fingertips, including the vertical difference. Height is measured in meters above the actor's root and accepts 0.3 through 2.4. The actual point is the nearest point on the prop's oriented collision box to the rest shoulder at that height. Nonsolid props use mesh bounds. These shapes approximate detailed surfaces.

Grove solves the elbow and shoulder after blending the motion clips. The hand stays aligned with the forearm. Speech can move the head, jaw and free arm. The reach fades as the target leaves the arm's range. A missing, hidden or unloaded target releases the hand. Play also checks the line between shoulder and target for obstacles. Clear the reach before deleting the target, or make both edits together.

This controls one visual contact per actor. It does not operate the prop, transfer items, articulate fingers, or add pathfinding. A turning actor can lose contact when facing away.

## What the feet follow

In Play, each ankle probes 0.28 m above and below ground level on an unscaled actor. Grove accepts static collision surfaces with an upward normal component of at least 0.7. Both legs keep their bone lengths. The rendered pelvis adjusts for height, shoes tilt to the surface, and a planted foot holds its world position through gradual walking turns. The other foot keeps its swing lift. The preview uses a flat floor and the low box tops of authored props. It does not query live physics for slopes or occlusion.

The actor's root and movement collider keep their original paths. Large drops, moving platforms, sharp turns and transitions into or out of a walk may break contact. A single probe per ankle cannot conform a shoe across a ledge. Imported skeletons and terrain navigation remain outside this feature.

## Verify

Run `godot --headless --fixed-fps 60 --script tests/ik_test.gd` from the project directory. The test compiles the example, opens the preview, loads a serialized world and starts the conversation. It checks hand and sole positions from the resulting bone transforms, independent of the solver. It also checks arm length, speech isolation, occlusion, missing targets, a sloped floor, a curved walk and separate step heights across the three Grove body profiles. The contact tolerance is 1 mm in the sampled poses.
