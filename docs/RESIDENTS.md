# Give actors memories and priorities

From an empty project, select **English → Auto**, paste this block, then **Preview → Apply → Play**. It uses the clock, two zones and a single performer. Combat, inventory, progression and the journal stay off. The resident test runs these same instructions.

```grove
Disable combat, inventory, journal and progression
Set clock to 08:00
Set clock rate to 10 minutes per second
Update offscreen actors every 2 seconds
Add a zone named Loft
Start in Main at (0, 7)
Add a portal named Lift at (8, 6) to Loft at (0, 4)
Add a portal named Stairs in Loft at (0, 7) to Main at (8, 4)
Add a console named Bell at (0, 3)
Add a console named Cancel at (0, -2)
Add an actor named Pia at (3, 0)
Set Pia's speed to 2 meters per second
At 08:00 send Pia to Main at (3, 0) to open the studio
At 09:00 send Pia to Main at (-4, 0) to rehearse
At 18:00 send Pia to Main at (4, 0) to rest
Set Pia's witness radius to 6 meters
When Pia sees me use Bell remember alarm and add 4 trust
When Pia sees me use Cancel remember cancellation and lose 5 trust
When Pia remembers alarm set warned true
When Pia trusts me at least 3 set friend true
Give Pia a goal named Watch with priority 80 when remembering alarm for 60 minutes in Main at (3, -2) to watch the signal
Give Pia a goal named Help with priority 20 when trust is at least 3 in Main at (0, 1) to help
Add dialogue welcome for Pia: "What should we do next?"
Add choice "Work together." to welcome if friend is true and warned is true then set partners true
Add choice "Later." to welcome
```

## Follow the change

1. Visit Pia before ringing the Bell. “Work together” is locked. Choose “Later.”
2. Use the Bell while Pia is within six meters of it. Pia remembers the signal, gains four trust and heads to the lookout. The Watch goal beats Help because its priority is higher. Both facts now allow “Work together.”
3. Take the Lift, save and reload in the Loft, then take the Stairs back. Sixty **game minutes** after the signal, Watch expires. With the example clock that takes six real seconds of simulation. Pia now chooses Help.
4. Use Cancel while Pia is close to it. Trust drops to −1. The choice locks again. Pia returns to the schedule entry that applies **now**. If Watch still has time remaining, it finishes first.

For an in-game readout of each actor’s trust, latest memory and decision, add `Enable journal` and open **J → Relationships**. To walk through the example at a slower pace, add `Set clock rate to 1 minute per second` on its own line. To test a full day automatically, run `godot --headless --script tests/residents_test.gd` from the project directory.

## Edit a single actor

| English instruction | Effect |
| --- | --- |
| `Set Pia's starting trust to -2` | Set the initial relationship with the player. Default 0. |
| `Set Pia's witness radius to 12 meters` | Choose a range from 0.1 to 256 meters. Default 8. |
| `When Pia sees me talk to Lee remember meeting` | Record a conversation without changing trust. Create Lee first. |
| `When Pia sees me enter Loft remember arrival and gain 3 trust` | Respond to arrival at the destination. Pia must be in the Loft near the arrival point. |
| `When Pia remembers arrival set pia_greeted true` | Expose a persistent fact for dialogue, goals, doors or other flag conditions. |
| `When Pia trusts me at least 5 set pia_ally true` | Replace the actor’s trust flag and threshold. A later loss can turn the flag off. |
| `Give Pia a goal named Guide with priority 90 when remembering arrival for 20 minutes and trust is at least 5 and flag open is true in Loft at (3, 1) to guide visitors` | Combine conditions. All must hold. Omit the duration for a permanent memory condition. |
| `Give Pia a goal named Pause with priority 15 when trust is at most -1 at (3, 1) to take a break` | Omit the zone for the actor’s authored starting zone. |
| `Remove Pia's goal Watch` | Delete a priority rule. Repeating the original command with the same goal ID instead replaces that rule. |
| `Remove Pia's memory alarm` | Remove the observation rule and its output. Remove any goals using that memory first. |
| `Clear Pia's memory flag for alarm` | Stop publishing the event flag and keep the memory. |
| `Clear Pia's trust flag` | Stop publishing the relationship threshold. |
| `Clear Pia's mind` | Remove all memory, trust and priority settings. Keep the schedule, simulation and any explicit reaction. |

A first instruction about an actor’s mind enables simulation automatically. For additional witnesses, repeat the instructions with their names. Memories and goal IDs are local to each actor. Use short IDs such as `opening_night`. Output flags are shared with the entire game, so assign unique names and use those flags only as conditions. If you change an output name, update any conditions that read it. Start a fresh run after changing memory definitions.

## Runtime rules

- **Events.** Use an object, collect a pickup, enter a zone, talk to an actor or defeat an enemy. Only successful actions count. A pickup can emit both use and collect. A portal can emit use at departure and enter at arrival. A use rule makes an otherwise inert prop interactive.
- **Perception.** Witnesses use their simulated position in the same zone and distance in the horizontal plane. The source is the object, actor, moving enemy location or arrival point. Walls, gaze and lighting do not affect this radius. Offscreen positions follow the configured actor update interval.
- **History.** Each actor supports up to 32 observation rules. Recent history stores the last 16 matching episodes with absolute game time, zone and location. Each named rule also retains its most recent time independently. Repetition renews the time window and never pays trust twice. Trust sums the starting value and all distinct awards before clamping to −100 through 100. Starting trust and each change must be whole numbers in that range.
- **Decisions.** An explicit flag reaction overrides actor goals. Of up to 16 eligible goals, the highest priority from 1 to 1000 wins. Equal priorities use alphabetical ID order. Memory windows last 1 to 525600 whole game minutes and cross midnight. After an interruption the actor chooses the current schedule entry, then a patrol, then home if no higher rule applies. A frozen clock holds time windows open.
- **Movement.** A chosen goal supplies a destination and activity label. Existing navigation handles travel and door conditions. A blocked destination retries until conditions change. Supply a usable route in both directions for cross-zone visits. An activity label alone cannot perform a custom action or create an animation.
- **Persistence.** Saves carry the individual relationship, event history and selected goal alongside the simulation clock and actor locations. An actor can switch goals while the player is in a different zone. The runtime uses authored rules and does not call a model during play.

See [Living regions](LIVING.md) for travel and scheduling and [English instructions](PHRASES.md) for flag conditions, dialogue and effects.
