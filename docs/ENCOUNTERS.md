# Encounters across terrain and inside buildings

Terrain and buildings work in a blank scene with combat disabled. To play a small combat example, paste this into **Brief** in a fresh project and review the changes. All names, rewards, items and opponents belong to the example.

```text
Enable combat, inventory and progression
Enable navigation
Start in Main at (0, 4)
Add a weapon named Arc worth 10
Make Arc a bolt weapon
Set Arc's magazine to 2
Set Arc's reserve to 4
Set Arc's reload time to 0.25 seconds
Set Arc's cooldown to 0.2 seconds
Set Arc's bolt speed to 32 meters per second
Set Arc's critical multiplier to 2
Add a pickup named Armory at (0, 2) for Arc
Add a drone named Unit at (0, -4)
Set the health of Unit to 38
Set the range of Unit to 14
Set the damage of Unit to 6
Give Unit guard tactics
Set Unit's attack interval to 6 seconds
Add a goal named Sweep: defeat Unit
When Sweep is complete give 12 XP
Set the biome of Main to snow
Flatten a pad named Site in Main at (0, 0) to 3 meters with radius 14
Add a lodge named Haven at (0, 0)
Resize Haven to 14 by 14 meters
Give Haven front and back doors
Add a partition across Haven
Add a crate named Cargo at (-5, -3)
Add a barrel named Drum at (5, -3)
Add a crate named Books at (5, 3)
Add a metal wall named Rack at (-4, 2)
```

Look down at Armory and press **E** to collect Arc. Press **I**, equip Arc and leave the pack. Fire through the central passage with **Space** or left click. A front lens hit deals 20 damage and a rotor hit deals 8. Press **R** to refill the two-round magazine. Move to either side of the passage to break the guard’s line of sight.

## Change one thing at a time

| Design question | Edit in English |
| --- | --- |
| Can the opponent use cover and come back out? | `Give Unit cover tactics. Set Unit's attack interval to 2.5 seconds. Set Unit's pursuit speed to 4 meters per second.` |
| Can the opponent chase through the doorway? | `Give Unit rush tactics. Set Unit's attack reach to 1.8 meters. Set Unit's pursuit speed to 4 meters per second.` |
| Can the player finish up close? | `Make Arc a blade weapon. Set Arc's critical multiplier to 2. Set Arc's cooldown to 0.2 seconds.` |
| Can the same scene support exploration? | `Disable combat.` |

To try the outdoor version, keep the first block through `When Sweep is complete give 12 XP` and replace the snow and lodge lines with the following commands **before** applying the brief.

```text
Set the biome of Main to meadow
Raise a hill named Ridge in Main at (0, -4) by 2 meters with radius 13
Add a metal wall named Baffle at (-2.8, -1)
Add a rock named Ledge at (4, -3)
Add a tree named Willow at (4, 3)
```

## What the simulation checks

- Detection and attack reach account for elevation. Configured opponents follow the terrain under their route. The cover search checks reachability and tests physical sight at the height of the enemy's center. A clear view through a window can coexist with a blocked walking path.
- A moving bolt sweeps the segment traversed each tick. A partition or ridge can intercept a fast shot. Blades preserve a precise hit on a visible region before assisting a near miss. The [weapon and tactics settings](TACTICS.md) describe the approximate hit regions, movement rules and limits.
- A save keeps player position, health, inventory, rounds, remaining enemy health, completed goals, defeats and rewards. Loading rebuilds opponents at their authored starts and clears awareness, projectiles, stun, attack clocks and unfinished reloads. A quickload resumes the persistent outcome, so the next movement or projectile can differ.

## Reproduce the trials

Run the short suite and optional extended trial from the directory containing `project.godot`.

```sh
godot --headless --fixed-fps 60 --script tests/encounter_test.gd
godot --headless --fixed-fps 60 --script tests/encounter_test.gd -- --soak
```

The [test](../tests/encounter_test.gd) compiles English briefs from blank scenes and uses the game controller, physical collision geometry and temporary save slots. Movement uses keyboard events. Aiming is automated, and the script invokes the controller’s inventory and save actions. These are fixed-step simulations with scripted players.

| Trial | Acceptance |
| --- | --- |
| Repeated duels | On both maps, replay a bolt duel and a blade approach twice each. Compare persistent outcomes, allowing 1 mm of position jitter and small clock and heading roundoff. Save and reload once with a damaged target and again after defeat. Verify a single reward. |
| Cover and pursuit | Test return fire, taking cover, resuming fire and pursuit on each map. A second approach through a window verifies that shots cross the opening and the pursuer goes through the door. |
| Obstruction | Test contact and 160 m/s shots across the lodge partition and a hillside wall. A separate canyon ridge blocks sight and a shot. An unobstructed slope puts the player beyond an 8 m detection radius. |
| Extended play | Each map runs 90 exchanges of 1,200 physics ticks at 60 Hz, or 30 simulated minutes per map plus setup and restores. The player returns to cover after each attack. All 90 rounds must reach the lens and defeat the 1,800 HP target. Restore every fifth exchange and on completion for 18 restores per map. |

The extended trial uses low incoming damage to isolate movement, cover, ammunition and save continuity. Its results describe the tested layouts and strategy. Human difficulty, custom character hit regions, large squads and device performance require separate evaluation.
