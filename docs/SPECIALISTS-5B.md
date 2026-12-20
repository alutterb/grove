# Four scoped specialists

Use **Brief** for local English commands or **Team** to ask a configured local language model to translate an assignment. Both routes use the same English compiler. You can use a different model for each role in [grove.agents.json](../grove.agents.json).

| Role | Team target | Writable field | Example request |
| --- | --- | --- | --- |
| economy | `world` | `exchange` | Stock Desk with 4 Ore at 2 Token each |
| diplomacy | `world` | `diplomacy` | Track relations between Tide and Sun as Coast |
| residents | `actors.ada` | `mind` on Ada | Set Ada's witness radius to 6 meters |
| deadlines | `goals.signal` | `timer` on Signal | Give Signal a deadline of 30 seconds |

## Try a mixed assignment

Start from an empty sky. In Team mode, the initial English sentences run locally before the model receives the four individual assignments. In Brief mode, remove each assignment prefix through its colon. Preview the resulting changes and routes before applying.

```text
Enable factions. Add a faction named Tide. Add a faction named Sun.
Add a key named Token. Add a key named Ore.
Add an actor named Ada in Main at (3, 0). Add an actor named Bo in Main at (-3, 0).
Add a console named Bell in Main at (0, 2). Add a console named Desk in Main at (4, -3).
Add a goal named Signal: use Bell. Add a goal named Close: use Desk.
@economy world: Stock Desk with 4 Ore at 2 Token each
@diplomacy world: Track relations between Tide and Sun as Coast
@residents actors.ada: Set Ada's witness radius to 6 meters
@deadlines goals.signal: Give Signal a deadline of 30 seconds
```

Check that Desk has four units, Coast watches Tide and Sun, only Ada has a witness radius, and only Signal has a deadline. To try the shop with funds, add `When Signal is complete give 4 Token` to the initial English instructions. The trade then depends on reaching Bell in time.

## Permissions and context

- Project changes in Team require the author's explicit `@economy world` or `@diplomacy world` assignment. A director cannot grant these permissions. A selected actor or goal limits a worker to that one record. Commands that switch targets, write extra fields or create records fail review.
- A local model returns one English sentence per assignment in a JSON object with a single `command` field. Grove resolves references and merges the change into the draft. A model cannot supply executable code or arbitrary operations through this route. English mode is the simplest way to make several coordinated edits to one field.
- Use `Enable factions` before the first diplomacy assignment. For residents alone, `Enable simulation` is enough. English can set up simulation automatically. A specialist cannot make an extra project change while editing its own field.
- The local model sees a limited list of relevant names and IDs. Name a target explicitly in large worlds. Review the generated operations for intent, quantities and units. Other settings are preserved by the English compiler, and preview checks the result against the world graph.
- The new permission names are `markets`, `relations`, `memory` and `timers`. A role's configured permissions cannot exceed the limits in the editor. [Local model setup](MODELS.md) explains how to configure the provider and filename.

## Verification

`tests/specialists_test.gd` checks all four roles, cross-role denials, selection changes, combined replay and parity between English and simulated model replies. With the optional live model flag it checks all four roles on individual requests. The test compares entire worlds to the output of the corresponding English commands so an extra change fails the check.

| Request to a local Qwen model | Expected change |
| --- | --- |
| Let reputation travel up to 3 hops. | Propagate standing up to three links. |
| Let the Desk sell 7 Ore for 3 Token each. | Set stock to seven, price to three and currency to Token. |
| Ada should notice events within 11 meters. | Change only Ada’s witness radius. |
| Give the player 45 seconds to complete Signal. | Change only Signal’s deadline. |

On the first attempt, a model omitted the quantity and returned a sentence the compiler rejected. The economy prompt now separates quantity from unit price for a single sale instruction containing two numbers. One passing example per role does not establish reliability over arbitrary phrasing. Review prices, quantities, target names and units before applying.

[Trading and crafting](EXCHANGE.md) · [Relations](DIPLOMACY.md) · [Residents](RESIDENTS.md) · [Deadlines](DEADLINES.md)
