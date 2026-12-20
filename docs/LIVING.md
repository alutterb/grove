# Direct a changing world in English

Use [world partitions](WORLD_PARTITIONING.md) to store large worlds in pages. **Project → Travel brief · Sky Post** demonstrates loading, travel and the in-game page monitor. Enter `Show partition stats.` in English to see reads and cache usage. Model streaming controls which objects appear on screen independently of page size.

Open **Project → New empty sky**. Select **English** and **Auto**, paste one instruction per line, then **Preview**. Inspect the proposed settings and records before **Apply** and **Play**. The same examples work in **Brief**, where periods can separate instructions. Both modes understand the patterns below offline. They resolve names without regard to case. Create a record before referring to it. For ambiguous names, use the full ID such as `actors.ada`.

## Watch a routine change

This example uses a clock, two scenes, one moving actor and a signal. All four RPG modules stay off. No dialogue, inventory, quests or combat are required.

```grove
Disable combat, inventory, journal and progression
Enable simulation
Start the clock at 07:59
Set clock rate to 2 minutes per second
Update offscreen actors every 0.5 seconds
Enable navigation, daylight and streaming
Set clearance to 0.5 meters
Set cell size to 16 meters
Set active radius to 1 cell
Prefetch 2 rings
Load 6 models per frame
Set world extent to 128 meters
Add a zone named Loft
Start in Main at (0, 7)
Add a portal named Lift at (2, -8) to Loft at (0, 4)
Add a portal named Stairs in Loft at (0, 7) to Main at (2, -5)
Add an actor named Ada at (3, 0)
Set Ada's speed to 1.5 meters per second
At 18:30 send Ada to Loft at (3, 3) to rest
At 08:00 send Ada to Main at (-8, 6) to tend the garden
When alarm is true send Ada to Loft at (4, 2) to hide
Add a console named Bell at (0, 3)
Add a goal named Signal: use Bell
When Signal is complete set alarm true
Add a tree at (-115, -72)
```

At 07:59 yesterday’s 18:30 entry still applies. Half a second later the clock reaches 08:00 and Ada heads for the garden. Approach the Bell and press **E**. Ada changes course, uses the Lift and heads for her hiding spot in the Loft. Follow through the Lift. To let her resume work, add a second signal and test from a fresh run.

```grove
Add a console named Reset in Loft at (-2, 1)
Add a goal named All Clear: use Reset
Require alarm is true for All Clear
When All Clear is complete set alarm false
```

A destination changes where the actor walks and what activity is recorded. “Tend the garden” is an activity label. It does not grow plants, add items or generate an animation. Use [goals and effects](PHRASES.md) for changes to the game state.

## Set the clock and movement

| Request | Meaning and limits |
| --- | --- |
| `Enable simulation` | Opt into the clock and actor simulation. Defaults include navigation and daylight. Older worlds retain their original behavior until opted in. |
| `Start the clock at 06:30` | Initial game time, default 08:00. Use 00:00–23:59, `7:45 pm`, `noon` or `midnight`. The setting applies to a new run. |
| `Set clock rate to 0.5 minutes per second` | Game minutes per real second, from 0 to 60. Default 1. |
| `Freeze time` | Set the clock rate to 0. Actors can still move and react. Set a positive rate to advance time again. |
| `Disable daylight` | Keep lighting independent of the clock. `Enable daylight` restores the cycle. |
| `Disable navigation` | Skip ordinary prop avoidance. Portal conditions still apply. `Enable navigation` restores obstacle routing. |
| `Set clearance to 0.6 meters` | Obstacle margin, 0.4–1.5 meters. Default 0.45. Larger margins can block narrow doors. |
| `Update offscreen actors every 2 seconds` | Inactive update interval, 0.1–10 real seconds. Default 1. Inactive actors can travel through open portals. |
| `Set Ada's speed to 2 m/s` | 0.1–8 meters per real second. `Reset Ada's speed` restores the default of 1.12. |
| `Disable simulation` | Clear global simulation settings, including streaming. Actor routines and faction rules stay on their records. Re-enable and restore any custom settings to run them again. |

Changing simulation controls, adding a stop or reaction, or setting actor speed opts into simulation. Use **Preview** to check global changes when working in a previously static scene. A command such as `Disable daylight` on a fresh world also creates the simulation settings. For a completely static project, omit those commands. Individual switches preserve other settings. Combine names as in `Turn off navigation, daylight and factions`.

## Edit one actor

| Request | Result |
| --- | --- |
| `Schedule Ada at 08:00 in Main at (-7, 4) to check the beds` | Replace the 08:00 stop and preserve the rest. |
| `At noon send Ada to (3, -2) in Main to greet visitors` | Insert a stop in chronological order. |
| `At 2 pm send Ada to (2, 4) to water seedlings` | Omit the zone to use the actor’s authored starting zone. |
| `Remove Ada's schedule at 08:00` | Remove only that minute. A missing minute produces a review error. |
| `Clear Ada's schedule` | Remove all daily stops. |
| `Make Ada patrol (2, 3) and (-5, 1)` | Set a loop of up to 64 waypoints in the starting zone. A schedule or matching reaction takes precedence. |
| `Clear Ada's patrol` | Remove the fallback route. |
| `When alarm is false send Ada to Main at (3, 1) to wait` | Replace the actor’s single reaction. An unset flag counts as false. |
| `Clear Ada's reaction` | Remove the override. |
| `Set its speed to 2 m/s` | Apply to the selected actor. `At noon send her to (4, -3) to rest` also follows the current selection. |

Each actor supports up to 24 distinct daily start times. Activity labels take 1–80 characters. A matching reaction takes priority over the most recent stop, then a patrol, then the starting position. A reaction uses one Boolean flag with an ID such as `alarm` or `gate_open`. Clearing the flag resumes whichever stop is current. An actor needs time to walk and an open route through any intervening doors. Add a return portal when a trip goes both ways. Actors use X and Z coordinates. On sculpted terrain, navigation accounts for the walking slope limit and the controller follows surface elevation. See [Navigation tiles](NAV_TILES.md) for wall clearance and route limits. Test the actual journey in Play, especially after moving obstacles or changing locks. A successful logic preview alone cannot guarantee arrival at a particular minute.

## Stream a larger scene

Set the extent **before** placing anything beyond ±45 meters. Coordinates are continuous across cells. The grid includes negative coordinates. Each portal destination remains a separate scene with its own grid.

| Request | Meaning and limits |
| --- | --- |
| `Enable streaming` | Activate cell loading in every zone. Default off. |
| `Set cell size to 16 meters` | Integer side length, 8–64 meters. Default 16. |
| `Set active radius to 1 cell` | 1–4 square rings around the player’s cell. Radius 1 gives a 3 × 3 area. Default 1. |
| `Prefetch 2 rings` | Total radius for advance preparation, 1–6. At least the active radius. Default 2. |
| `Load 6 models per frame` | Budget for new models after initial loading, 1–128. Default 6. |
| `Set world extent to 128 meters` | Integer distance from center on each axis, 45–1,024 meters. Default 45. At 128 the valid coordinates run from −128 to +128. |
| `Disable streaming` | Retain the tuning and return to ±45 meters. Move outlying positions, arrivals, patrols and stops back inside the bounds first. |

Editing stream settings turns on streaming unless you previously disabled it explicitly. With streaming already disabled, use `Enable streaming` to activate the saved values. Larger rings keep more models active and can increase work per frame. The load budget does not guarantee a frame rate or a memory ceiling.

## Add optional relationships

Use the first world above and start a new run after these edits. Broadcast listens for the same Bell as Signal. Both can complete in a single interaction, preserving the existing alarm rule.

```grove
Enable factions
Add a faction called Guild
Add a faction called Market
Add a faction called Port
Link reputation from Guild to Market by -50%
Share reputation from Guild to Port by +25%
Set Guild's drift to 3 per hour
Add a goal named Broadcast: use Bell
When Broadcast is complete give 4 rep with Guild
```

At 08:00 the Guild gains 3, Market loses 2 and Port gains 1. Using the Bell adds 4, −2 and 1 respectively. Each directed link applies once to a direct change, rounded to the nearest whole point. Linked changes do not propagate again. Drift is applied per crossed game hour and can be negative. Both percentages and hourly drift accept integers from −100 to 100. Groups can represent teams, clubs or any other collective with a score. They do not require the progression module.

| Request | Result |
| --- | --- |
| `Share reputation from Guild to Market by 20%` | Replace just the Guild → Market percentage. The reverse direction needs its own link. |
| `Remove link from Guild to Market` | Keep the link to Port and remove only the link to Market. |
| `Set Guild's drift to -1 per hour` | Decrease the Guild score each game hour. |
| `Clear Guild's drift` | Stop the hourly change. |
| `Disable factions` | Suspend propagation and drift. The records and direct reputation effects remain. |

Adding a link or drift enables faction dynamics unless explicitly disabled. Re-enable with `Enable factions`. If the global simulation settings were cleared, enable factions again to use the stored relationships.

[English reference](PHRASES.md) · [Briefs](BRIEFS.md) · [Capability tracker](CHECKPOINTS.md)
