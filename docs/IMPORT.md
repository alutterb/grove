# Bring a browser Grove project into Godot

1. In the original browser editor, select **Export → Project JSON**. Keep that file and make a backup of your Godot world before replacing it.
2. In the Godot Grove editor, select **Project → Import world or browser Grove JSON…** and select the exported project. Review the proposed world and conversion notes. Import replaces the whole world when accepted.
3. Play from the starting zone. Check the player’s footing, clearances, pickups, gates and portal arrivals. Rebuild any reported event rules in the new quest and dialogue system.

The converter reads project data only. Playable HTML, source ZIPs and standalone specialist settings are separate formats. The browser project is unchanged. Godot keeps its own specialist configuration.

## What carries over

| Browser data | Godot result |
| --- | --- |
| Project name and creative direction | Title, mood, graphics, voice and notes. Mood intensity is renderer-specific. |
| Scenes and player markers | One zone per scene. Start in the first scene whose ID differs from the original vale and frost samples, or the first scene if only samples remain. A visible player sets the zone entry, otherwise the default is (0, 7). |
| Coordinates | X/Z stay in meters. Y supplies elevation. |
| Objects | Names, extra fields, colors, textures, scales, yaw and text carry over. IDs keep their spelling. Repeated IDs across scenes receive a suffix. |
| Collectibles and chests | Interact to take one token each. A coin threshold becomes a minimum shared token count, with no spending. Text appears as a short conversation. |
| Portals | A linked portal leads to the corresponding zone entry. An unlinked finish or win trigger becomes a console that completes a quest. |
| Hostile objects | Chasing and damaging objects and patrolling slimes become hostile drones. Their records keep their text. |

Sky scenes use empty space with an invisible floor. Meadows use the oasis setting. Snow and volcanic scenes use the industrial setting. The zone description records the old environment. Review the conversion notes for each affected object. Hidden objects become visible, custom meshes become boxes, and unsupported library models receive substitutes. Rebuild browser event rules, individual art direction, object locks, weather, path layout, movement, and collision overrides manually or through the Godot editor’s supported phrases.

The importer checks the browser file structure and record IDs. Unknown fields and unresolved destinations stay in the world. Use **Check routes** to inspect the result.

