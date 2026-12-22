# Optional encounters

**Relay Arena** is one possible use of these tools. The movement, voice and art systems also work with combat disabled. Existing games keep their prior encounter rules until you specify a new tactic or weapon profile. With combat disabled, hostile models, firing and reloading are inactive.

To play the [arena brief](../examples/relay_arena.brief.txt), choose Pilot or Warden. Face Armory, press **E** to collect Arc and receive 50 XP. Open **I**, equip Arc and close the pack. Aim at a drone with the mouse or arrow keys and Page Up or Page Down. Fire with **Space** or left click. Press **R** to reload. Advance toward the towers for the second unit. The optional builds share the same objectives.

## Direct a group in English

Create the world in **English** from an empty sky, or use **Brief** to review the changes. Each command also works on a selected enemy or weapon by referring to it as `it`. For a possessive use the name, e.g. `Scout's`.

```text
Enable combat and inventory
Add a drone named Scout at (0, -4)
Add a drone named Kite at (5, -6)
Give Scout cover tactics
Give Kite flank tactics
Assign Scout to squad Amber
Assign Kite to squad Amber
Add a metal wall named Barrier at (-3, -2)
Set the range of Scout to 12
Set Scout's field of view to 140 degrees
Set Scout's pursuit speed to 2.4 meters per second
Set Scout's memory to 4 seconds
Set Scout's attack reach to 8 meters
Set Scout's attack interval to 1.8 seconds
Add a weapon called Arc worth 18
Make Arc a bolt weapon
Set Arc's magazine to 4 rounds
Set Arc's reserve to 24 rounds
Set Arc's reload time to 1.2 seconds
Set Arc's bolt speed to 28 meters per second
Set Arc's gravity to 2 meters per second squared
Set Arc's cooldown to 0.4 seconds
Set Arc's stun duration to 0.3 seconds
Set Arc's critical multiplier to 1.5
Set Arc's weapon range to 18 meters
Add a pickup named Armory at (0, 4) for Arc
```

| Request | Effect |
| --- | --- |
| `Give Scout guard tactics` | Hold position, turn toward the last sighting and fire at visible targets. |
| `Give Scout cover tactics` | After firing, seek a reachable position where a ray to the player is blocked. Move to peek out as the weapon becomes ready. An open arena may have no cover. |
| `Give Scout flank tactics` | Move laterally while closing the distance. Reverse sides at blocked approaches. |
| `Give Scout rush tactics` | Pursue a sighting and close to short range. |
| `Remove Scout from its squad` | Stop sharing sightings. |
| `Clear Scout's tactics` | Return to the original close-range enemy behavior. |
| `Make Arc a pulse weapon` | Immediate, aimed segment. Physical barriers stop it. |
| `Make Arc a bolt weapon` | Fire a moving projectile. Adjust speed and gravity independently. A moving target may evade the shot. |
| `Make Arc a blade weapon` | Short, assisted strike at the visible selected target. No ammo. Switching to blade clears ballistic, magazine and range overrides. |
| `Clear Arc's weapon settings` | Return to the original weapon rules. |

## Tune the defaults

The ranges below describe the English commands. Grove stores model-supplied weapon and enemy fields even when they fall outside these ranges.

| Control | Allowed range | Default |
| --- | --- | --- |
| Enemy detection range | 1–30 m | 10 m |
| Field of view | 15–360° | 180° |
| Pursuit speed | 0.2–8 m/s | 1.96 m/s |
| Sighting memory | 0.2–30 s | 4 s |
| Attack reach | 1–30 m | Rush 1.86 m, others 9 m |
| Attack interval | 0.2–10 s | 1.3 s |
| Magazine / reserve | 1–500 / 0–100,000 whole rounds | 6 / 24 |
| Reload time | 0.1–15 s | 1.2 s |
| Weapon range | 1–60 m, blade 1–4 m | 18 m, blade 2.8 m |
| Cooldown | 0.06–5 s | 0.34 s, blade 0.42 s |
| Bolt speed / gravity | 1–160 m/s / 0–30 m/s² | 26 m/s / 0 m/s² |
| Stun duration | 0–5 s | 0 s |
| Critical multiplier | 1–5 | 1.5 |

Enemy profiles live in `enemies.<id>.tactics`, with fields such as `style`, `squad`, `speed`, `memory`, `interval`, `fov` and `reach`. The existing enemy `range` controls detection. Perception requires line of sight, range and facing. Squad members in the zone can investigate a shared position until its timestamp expires. A hit alerts the victim. Attackers still need their own sighting to shoot. Movement uses the planar scene navigator and its authored clearance. Keep navigation on for obstacle detours. Units can overlap one another.

Weapon profiles live in `items.<id>.weapon` on weapon items with fields such as `type`, `magazine`, `reserve`, `reload`, `range`, `cooldown`, `speed`, `gravity`, `stun` and `critical`. On a drone, the front lens is a critical region, the hull takes normal damage and rotors take 75% rounded damage with double stun, using approximate spherical hit regions. An enemy with [another look](#change-how-an-enemy-looks) has one hit region, its bounding box, which takes normal damage and stun. A stun suspends movement and firing. Ammunition is per item ID. A shot consumes a round even if it misses. Configured ranged weapons have a finite supply, and another copy of the same item shares that supply.

Player saves include loaded and reserve rounds, health, defeated enemies and encounter rewards. An approved migration requires compatible ammunition capacities. A negative magazine or reserve in project data plays as unlimited. Menus pause combat. Changing zone or loading a save clears projectiles, awareness, stun and unfinished reloads. Offscreen enemies outside the streaming window stop fighting. There is a simultaneous limit of 96 projectiles and at most 16 new navigation or cover searches in each tick.

## Change how an enemy looks

An enemy is a drone unless its record in `enemies.<id>` has a look. A connected model can set these fields, or you can [attach a Godot scene](FORGE.md#show-a-godot-scene-on-a-prop) to the selected enemy.

| Look | Fields |
| --- | --- |
| Character | `kind` set to `actor`, or a `rig`, with an optional `expression` |
| Object | A prop `kind` or `box_size`, with optional `texture` and `finish` |
| Custom shape or Godot scene | `mesh`, which replaces any other look. A custom shape can also have a `finish`. |

`scale` and `yaw` work with every look. `color` tints every look except a Godot scene, which keeps its own materials. Enemies always follow the ground, so `elevation` has no effect.

## Compare your builds

```sh
godot --headless --fixed-fps 60 --script tools/balance.gd -- examples/relay_arena.brief.txt arc 8 50
godot --headless --fixed-fps 60 --script tests/balance_test.gd
godot --headless --fixed-fps 60 --script tests/tactics_test.gd
```

The comparison command accepts a JSON world or a `.brief.txt` path, a configured weapon ID, a duration in whole seconds from 1 to 60 and starting XP. The last two settings default to 12 seconds and 0 XP. It equips the weapon, holds the player at spawn, aims at the nearest visible center every six ticks and reloads as needed. Each build runs through the same live game controller. The command prints JSON with shots, hits, reloads, ticks, remaining health and outcome. No design or save is written.

Compare results in a controlled layout. The arena has an opponent behind a wall, so a stationary trial can time out. The regression test uses a separate open layout with two guards, one pulse weapon and identical XP. It repeats each profile twice to check reproducibility. The comparison measures a fixed strategy, and cannot predict how a person will play or whether a new map is fair.
