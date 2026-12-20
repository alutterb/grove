# Player builds and skill gates

Builds are optional choices for a new run. An authored preset supplies starting skill bonuses and a series of perks. The player can take the preset or redistribute the starting points. A project without builds starts directly in the scene. Disabling progression suspends build selection and bonuses while retaining the definitions.

## Try two routes in one world

From a blank project, paste this into **Brief** and select **Preview**. The three targets should all have routes. Apply and play. The example uses skill checks with combat, inventory and journal disabled.

```text
Disable combat, inventory and journal. Enable progression.
Set the build budget to 4 points. Set each level to 50 XP.
Add a build named Guide with 2 speech and 2 repair.
Add a build named Warden with 3 combat and 1 repair.
At level 2 give Guide a perk named Insight for 1 speech.
At level 2 give Warden a perk named Shield for 2 armor.
Add a console named Lesson at (0,3). Add a goal named Study: use Lesson.
When Study is complete give 50 XP.
Add a gold lantern named Broadcast at (2,3). Require speech >= 4 for Broadcast.
Add a blue lantern named Backup at (-2,3). Require combat >= 4 for Backup.
Add a goal named Send: use Broadcast. Add a goal named Rescue: use Backup.
```

- **Guide** starts with speech 3. Use Lesson to earn 50 XP once. Insight raises speech to 4. Use Broadcast to complete Send.
- **Warden** starts with combat 4. Use Backup immediately to complete Rescue. The Shield perk raises armor at level 2 and applies when combat is on.
- **Adjust points** lets you trade bonuses before starting. Use the minus and plus buttons until all available points are assigned. Your chosen profile keeps its perks. A custom allocation can open different routes.

The checker finds a path for each objective independently. It searches the authored presets, one per playthrough. A route begins with the selected build. The checker does not try every custom allocation or certify that all objectives can be completed together. As elsewhere, physical navigation, timing and combat difficulty need playtesting.

## Edit builds in English

In **English**, use one command per line. In **Brief** you can also combine complete sentences.

| Request | Result |
| --- | --- |
| `Set the build budget to 6 points` | Give each starting profile a ceiling of six points. The default is 4. |
| `Set each level to 100 XP` | Award a new level each time total XP increases by 100. The default is 50. |
| `Add a build called Field Tech [tech] with 1 speech, 1 combat and 4 repair` | Create a new profile with a stable ID. Set the budget to at least six first. |
| `Add a build named Visitor with no points` | Leave the starting bonuses empty. |
| `Allocate 2 speech and 2 repair to build Guide` | Replace the whole starting allocation. Omitted skills get no bonus. |
| `At level 3 give Guide a perk named Insight for 2 speech` | Add a perk or replace its matching name in this profile. |
| `At level 1 give Warden a perk named Momentum for 2 damage` | Apply a bonus immediately. |
| `Remove perk Insight from Guide` | Delete one perk. |
| `Remove build [tech]` | Delete one profile by stable ID. |
| `Clear builds` | Remove every profile, budget and XP setting. |
| `Disable progression` | Turn off progression without deleting the definitions. |
| `Enable progression` | Restore progression and any configured builds. |

There are up to 12 profiles. Keys 1–9 select the first nine in ID order, and the menu can select any profile. The point budget is 1–30. Presets can spend less than the budget. Each profile has up to 24 uniquely named perks. Profile and perk names use up to 48 characters. Set the XP interval from 1 to 100,000. Each perk adds 1–100 points to speech, repair, combat, damage or armor from its chosen level onward. Level runs from 1 to 100.

## How changes affect play and saves

Each skill starts at one. Earned changes modify base skill counters, while starting points and unlocked perks are separate bonuses. A skill check reads the sum. A cost draws only from the base counter, so spending a temporary bonus cannot damage the underlying allocation. Combat contributes two damage per point above one. Damage perks add to the attack, and armor perks add to equipped protection. A successful hit still deals at least one damage after armor.

The selected profile and allocation are stored with the save. Levels and perk bonuses are derived from total XP and the current profile rules each time they are read. Loading a save never grants a perk twice. **Keep compatible saves** can carry an allocation across a new preset distribution or perk change. Review all changes to perks and level thresholds because those take effect immediately on load. Keep the same profile IDs and avoid lowering the point budget. Adding or removing the whole build system requires a fresh run. A changed ammunition capacity, or a change to the set of ranged weapon IDs, also requires a fresh run.

Run `python3 tools/verify.py --only builds_test` for isolated checks of English edits, budget limits, custom choices, XP, exclusive routes, ammunition and saved progression.
