# Review continuity before a change compounds

Enter `Review continuity.` in Grove. The review checks the project or the draft under review without editing it. The results are advisory. You decide whether an isolated place, an unused stage or a deliberately misleading clue belongs in the game.

## Find a gate that locks itself

In an empty project, try these instructions in English. Preview and apply them.

```text
Disable combat, inventory, journal and progression.
Add an empty scene named Annex.
Add a portal named Gate in Main at (0, -3) to Annex at (0, 4).
Add an actor named Lux in Annex at (2, 0).
Add a line named Welcome for Lux: "I can open the annex."
Add a choice "Unlock it" to Welcome then set admitted true.
Require admitted is true for Gate.
```

Run `Review continuity.` The review finds three problems. Gate requires `admitted`, Annex has no usable entrance, and Welcome has no accessible speaker. Trace the first finding backward. The only way to set `admitted` is to speak to Lux, and Lux is behind the locked gate.

Keep the gate and add a second way to gain entry.

```text
Add a console named Desk in Main at (2, 2).
Add a line named Offer for Desk: "Need access?"
Add a choice "Yes" to Offer then set admitted true.
```

Review the draft again. These three findings disappear. Play from a fresh start, use Desk and choose Yes. Enter the annex and talk to Lux. The [regression test](../tests/continuity_audit_test.gd) runs these exact edits and calls the game’s own dialogue and interaction functions to confirm the repair.

## Read the report

- The first findings concern requirements that a player could encounter. Each entry names the affected record and its blocked prerequisite. A record can have more than one unmet requirement.
- A sequence such as `flags.admitted → dialogue.welcome.choices[0]` means that the flag depends on that choice. Follow the arrows backward from an effect to one unavailable source. Choice indices begin at zero. When several sources are unavailable, the report shows their count and one example chain.
- A missing entrance can hide many conversations. The review counts affected scenes and lines individually, then reports the total reachable choices so you can see the downstream cost. A line that has no source gets one finding for the line as a whole. Its hidden choices are already reflected in the counts.
- [Authored facts](LORE.md) keep branch and date scopes. Conflicting values, changed sources, stale text and manual edits appear alongside access issues. A designated exception is excluded from value conflicts. A protected use is excluded from dependent text repairs and warnings. A changed source can still need review. Design decisions requiring attention are added separately by the project memory query.
- `Review continuity with 20 results.` limits the displayed entries. The default is 100 and the maximum is 4,096. Access counts use the whole graph. The independent fact checker reports up to 100 lore issues. The summary and truncation flag identify this cap.

## What the review can establish

Grove starts with the initial zone and follows rules for portals, pickups, dialogue, objectives, encounters, items, crafting and trade. An ordinary flag starts false and an unset quest starts at `none`. An effect that writes false never grants a requirement for true. A dialogue speaker name alone does not start a conversation. At least one reachable actor, object or prior choice has to open the line. A player starting in a scene does not fire an enter event.

The [reviewer](../addons/grove/continuity_audit.gd) indexes each prerequisite once per rule. As a new condition becomes possible it wakes the rules waiting on it. A rule qualifies when all of its prerequisites are possible. Any qualifying rule can provide its output. This process ends when nothing new qualifies. Even a long chain of mutually dependent conditions stays blocked without an initial way in. The calculation traverses dependency links instead of enumerating every combination of choices. Explanations are shortened independently of the calculation.

**Potentially reachable** means the review found no structural barrier under these assumptions.

| Assumption | Consequence |
| --- | --- |
| Outcomes survive in the analysis after another choice supersedes them. | Conditions seen on mutually exclusive branches can appear possible together. Flag resets, exact quest timing and the order of repeated actions need replay. |
| An obtainable item can satisfy any quantity. Skill and reputation thresholds may be achievable. | Costs, supply, capacity, repeat purchases, build limits, survival and combat balance require playtests. |
| A scheduled or reactive actor may be encountered in transit. Derived trust, witness and diplomacy flags can become available. | The review can miss an unavailable person or a threshold that cannot be reached. |
| A portal can be used when its conditions permit it. Event sources may be used in the required order. A timer may expire or restart. | Collision, timing, travel, objectives consuming the same action and one-way traps need separate verification. |
| The review starts from the current project’s initial state. | Test old saves, migrations and ongoing choices separately. |

Use [campaign analysis](CAMPAIGN.md) to investigate a bounded set of concrete states and reproduce findings. Run a player test for movement and timing. Review text and consequences yourself when the intended meaning or quality matters.

## Repeat the checks

From the project folder run `python3 tools/verify.py --only continuity_audit_test`. The test includes a 240-link chain built in reverse declaration order, an unseeded dialogue loop, a circular gate, an alternative route, conditional lines, a missing quest stage, timed failure effects, item costs, resource producers, exceptions, a capped lore report and a deliberately optimistic case that fails in the live state.

The same script accepts a path to an exported Rain Organ world for an additional in-memory check. It edits the portal at reed 120 to require a signal available only in reed 121 and verifies that 122 zones become inaccessible. The saved project stays untouched.

```sh
godot --headless --fixed-fps 60 --script tests/continuity_audit_test.gd -- /absolute/path/to/Before.json
```
