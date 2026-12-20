# Direct actors through stacked spaces

Start in **New empty sky**. Enter this block in **English**, preview it and apply it. A five-story structure includes external stairs, landings and bridges. The room centers all share the same map coordinates.

```text
Build a five-story lodge building named Ray at (0, 0).
Add an actor named Ari on Ray 1.
Have Ari patrol Ray 1 then Ray 3 then Ray 5.
Set the walking speed of Ari to 3.
```

Click **Paths** or enter `Show Ari's patrol.` in Studio. Inspect the route between floors, then run the scene. To split creation and placement across edits, use `Add an actor named Ari at (0, 0).` followed by `Place Ari on Ray 1.`

## Pick a point

Each row below is a separate edit to try after building Ray. Use a name, a qualified record such as `props.ray_3`, or `it` for a selected actor.

| Request | Result |
| --- | --- |
| `Move Ari onto Ray 3 at (2, 1).` | Start at that world point on the third floor. Grove samples the surface height, including on slopes. |
| `Place Ari on Ray landing 2.` | Use the landing's center and zone. |
| `Move Ari to (0, 0) at elevation 4.` | Set the absolute height to four meters. |
| `Set the elevation of Ari to 0.` | Explicitly set world height zero. |
| `Reset the elevation of Ari.` | Use terrain height for the start. Other stops keep their own heights. |
| `Have Ari patrol Ray 1 then (1, 2) at elevation 4 then Ray 3 at (2, 1).` | Mix named and numeric stops in order. |
| `Have Ari patrol (0, 0) then Ray 3.` | Use terrain for the first point and the third floor for the second. |

Grove resolves names when you make the edit. Reissue the affected commands after moving a destination. A point on a named surface must lie inside its footprint. A numeric height can describe an unsupported point. Check the path after changing geometry, doors or destinations.

## Add a routine

Try this block after the patrol example.

```text
Schedule Ari at 08:00 to Ray 3 for Display.
Schedule Ari at 17:00 to Main at (0, 0) at elevation 4 for Repair.
When alert is true send Ari to Ray 1 for Respond.
Give Ari a goal named Sound with priority 5 when music is true to Ray 5 for Observe.
```

The active reaction wins, followed by an eligible resident goal, then the most recent daily stop, then patrol. Before 08:00 the previous day's 17:00 stop still applies. Enter `Show Ari's schedule.` to inspect it. Use `Clear Ari's schedule.` to return to the patrol when no goal or reaction is active. The flags in these examples must be set by gameplay for their conditions to fire.

A patrol has up to 64 points within the actor's home zone. Schedules, reactions and goals can target a room in another zone if usable portals connect the spaces. Use `to Main at (x, z) at elevation Y` for an explicit zone and height. When a zone and surface share a name, the zone takes precedence before coordinates. Qualify the surface with `props.` to disambiguate.

## Configure a model

English and Brief enable simulation for elevated movement and preserve existing simulation settings. A ground-only patrol still works without simulation. With **Local LLM**, enable simulation first, then select the actor. The [model guide](MODELS.md#direct-actors-between-floors) describes each role and an AI team example. The automated specialist tests use scripted model replies.

See also [walkable structures](LEVEL_ENGLISH.md) and [living world](LIVING.md).
