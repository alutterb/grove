# Reputation and faction relations

A faction can represent a team, a settlement, a school or any group that keeps a score. Use signed links to pass a change along a network. A **pact** watches two groups and exposes their current relationship to the rest of the world. Both features work with the progression, combat, inventory and journal modules off.

## Try a two-zone example

Open a blank world, paste these sentences into **Brief** and preview the routes. Choose a build when you start a playthrough. These two paths are alternatives.

```text
Disable combat, inventory and journal. Enable progression.
Set the build budget to 2 points.
Add a build named Guide with 2 speech. Add a build named Maker with 2 repair.
Link Main to Harbor. Add a faction named Tide. Add a faction named Relay. Add a faction named Sun.
Share reputation from Tide to Relay by 50%. Share reputation from Relay to Sun by -50%.
Propagate reputation up to 2 hops. Track relations between Tide and Sun as Coast.
Set Coast's conflict threshold to 10. Set Coast's alliance threshold to 5.
Use treaty as the ceasefire flag for Coast.
Add a console named Signal in Main at (0, 3). Add a goal named Send: use Signal.
When Send is complete give 8 rep with Tide.
Require coast_conflict is true for main_to_harbor.
Add an actor named Reed in Harbor at (4, -3).
When coast_conflict is true send Reed to Harbor at (4, 0) to watch the crossing.
Add a console named Desk in Harbor at (0, 2).
Add a line named Terms for Desk: "What should we do?"
Add a choice "Pause" to Terms if coast_conflict is true and speech >= 3 then set treaty true.
Add a choice "Restore service" to Terms if repair >= 3 and coast_conflict is true then give 7 rep with Sun.
Add a choice "Leave" to Terms.
Add a lantern named Bell in Harbor at (3, 2). Require coast_ceasefire is true for Bell.
Add a lantern named Beam in Harbor at (-3, 2). Require coast_allied is true for Beam.
Add a goal named Pause: use Bell. Add a goal named Join: use Beam.
```

Use Signal once. Tide gains 8, Relay gains 4, and Sun loses 2. The gap between Tide and Sun reaches 10. Their conflict opens the portal and sends Reed toward the crossing, even while Harbor is offscreen. Cross over and use Desk.

| Starting build | Choice | Result |
| --- | --- | --- |
| Guide | Pause | The treaty starts a ceasefire. Use Bell to finish Pause. |
| Maker | Restore service | Sun rises to 5, both groups meet the alliance threshold and the gap falls to 3. Use Beam to finish Join. |

Save in Harbor after the choice and reload. Your route remains open, and Reed stands down. The return portal stays open throughout. Once the conflict ends, the outbound route from Main closes. For repeat visits, set a persistent flag when Send completes and use that flag to open the portal.

## Edit relationships in English

| Request | Behavior |
| --- | --- |
| `Propagate reputation up to 3 hops` | Set the maximum number of links traveled per change, from 1 through 6. The default is 1. |
| `Share reputation from Tide to Relay by -25%` | Send a signed percentage from one group to another. Each direction has its own link. |
| `Set Tide's drift to 4 per hour` | Apply a direct change each game hour. Drift and links accept whole numbers from −100 through 100. |
| `Track relations between Tide and Sun as Coast` | Watch one pair of distinct factions. Each pair can appear once. Up to 64 pairs can be tracked. |
| `Set Coast's conflict threshold to 12` | Use the absolute gap between the two standings. The default is 10. |
| `Set Coast's alliance threshold to 3` | Require both standings to reach this minimum. The default is 5. Both thresholds accept integers from 1 through 1,000,000. |
| `Use treaty as the ceasefire flag for Coast` | While treaty is true, a ceasefire takes precedence. Set it false through a choice or reward to resume the relationship implied by the current scores. |
| `Clear ceasefire flag for Coast` | Disconnect the override. Keep the flag available for other rules. |
| `Remove pact Coast` | Stop tracking this pair. Edit gates that still depend on its outputs. |
| `Clear diplomacy` | Remove all pacts and restore one-hop sharing. Existing links and hourly changes remain. |
| `Disable factions` | Suspend sharing and hourly changes. Pacts read as neutral. Direct changes still apply. Use `Enable factions` to reactivate. |

An edit enables faction simulation unless you explicitly disabled it. Pair names become lowercase IDs up to 38 characters long, beginning with a letter. Spaces become underscores. Each pair produces four read-only flags. Exactly one is true, in this order of priority.

1. `coast_ceasefire` while the optional override is true.
2. `coast_conflict` when the absolute gap reaches the conflict threshold.
3. `coast_allied` when both standings reach the alliance threshold.
4. `coast_neutral` otherwise.

Read those flags from dialogue choices, goals, portals, actor reactions and other conditions. Use a separate input such as `treaty` to influence the outcome. Relations reflect the player's standing with each group. Authors define the consequences. The factions have no independent war planner.

## Predict a chain

For each source, Grove follows directed links one step at a time. Each share rounds to the nearest integer, with halves rounded away from zero. Zero shares stop. If several nonzero shares reach a group at the same first step, Grove adds them and caps the magnitude at the original direct change. Equal and opposite arrivals cancel. Later paths to that group are ignored for this source, so cycles cannot feed back. Separate direct changes in the same action each propagate independently before their results are added together. Hourly drift uses the same rounding for each crossed hour.

In the example, adding `Set Tide's drift to 4 per hour` lets the conflict arise after two game hours even if no one uses Signal. Test timed behavior and actor movement in Play. Route search checks discrete actions and has a state limit, so a large number of repeatable rewards can exhaust the search budget.

Pact settings and the propagation limit live in the project's `diplomacy` field. A save stores ordinary standings and flags, and loading verifies that the computed flags match. Changing those settings or remapping faction IDs in a project with diplomacy requires a fresh run.

[Simulation and actor routines](LIVING.md) · [Player builds](BUILDS.md) · [Briefs](BRIEFS.md)
