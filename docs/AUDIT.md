# Campaign logic audit

Use `Audit campaign` to check every quest, ordered goal and region. The audit reads the world in memory, runs the game rules on copies and leaves the world and saves unchanged. A campaign can consist entirely of events, portals and goals.

| Request | What to look for |
| --- | --- |
| `Audit quest Water` | A route to an ending, plus reachable stages where all endings become impossible |
| `Audit goal "Round Trip"` | Event order, the first missing step and trapped partial progress |
| `Audit dependencies` | Unset prerequisites, closed gates, disconnected zones and provider references |
| `Audit deadlocks` | Started quests or goals stranded on some branch, even when an alternative branch works |
| `Audit rewards` | A payout replayed twice with equal gains and no net resource cost |
| `Audit campaign with 2500 states` | The full check with a larger search budget |

A quest or goal accepts a name or an ID in any letter case. Use an exact path such as `quests.water` when several match. A scoped check still explores shared prerequisites across the world. Add `with N states` to any request. The default is 1,500, with a range of 1 to 10,000.

## Automation

From the Godot project folder, capture a machine-readable report with

```sh
godot --headless --no-header --script tools/audit.gd -- --input examples/last_relay.json --text "Audit campaign" > audit.json
```

The default file is `world/game.json`. Exit status 1 indicates an invalid input or request. Review `truncated`, `findings_clipped` and `findings` even on exit 0. The editor summary abbreviates long traces. The JSON report includes full ordered `steps` and `actions`, plus the first verified completion under each reached `targets` entry. Use `Explorer.replay(w, entry.actions)` to reproduce a witness. The original choice indices remain stable when some responses are hidden.

* `dependencies.needs` lists requirements, costs and ordered events. `providers` indexes declared sources and `zones` lists portal links. A provider can itself be gated or insufficient. `blocked_gate` includes an example unmet condition. `missing_source` checks true flags, quest stages and item sources. Flags and items that a [game script](SCRIPTS.md) can set or give count as declared sources.
* `unreachable`, `unreachable_stage` and `unreachable_region` refer to the explored logic model. A quest can have several mutually exclusive endings. Each independently reachable ending is valid.
* `deadlock` means the target is in progress and no successful completion remains in the explored graph. A reverse search starts at **every** completion. Its witness replays the entry into the trapped branch. An optional one-way journey may be intentional. Check return portals, spent keys and mutually exclusive flags.
* `repeat_reward` is a candidate exploit. The replay checks two iterations from `loop_start` with identical gains in XP, stock, skills or standing. Both restore the zone, conversation, flags, quests, goals, one-shot collections, defeated enemies and build. Decreasing health or a net resource debit disqualifies the loop. Keep intentional farming, or require an unset claim flag and set it in the payout. Two iterations do not prove infinite repetition.

## Limits

Search assumes free travel within a zone, combat victory, preset builds and a world clock frozen at spawn. Deadline clocks advance when a planned action explicitly waits for the next expiry. Trade, crafting, station funds, memories and pact thresholds participate in route checks. Physical travel time is outside the logic model. It reuses the route planner's threshold abstraction for monotone resources, preserving spendable counters. It does not simulate optional item use, geometry, scheduled movement or combat difficulty. Reward search inspects dialogue payouts, including a following Escape, on ancestor paths of up to 32 actions. It can miss longer cycles, cycles across merged branches and composite trades. Use seeded simulations and physical walkthroughs for complementary checks.

Search stops at its state budget, 24,000 attempted actions or a 1.2-second exploration budget. Dependency rows, targets, replays and findings are capped at 8,192, 256, 128 and 48 respectively. A cut-off search retains verified witnesses and marks unseen routes unknown. A clean report does not establish correctness beyond this model.
