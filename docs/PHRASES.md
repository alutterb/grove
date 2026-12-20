# Offline commands

Offline commands run inside Grove with no account, internet access, or AI model. Make sure the prompt bar reads `No AI · offline commands` (if a model is active, click **AI setup** and choose **No AI (offline)**). Paste one instruction per line, click **Preview** (or press **Ctrl+Enter** / **Cmd+Enter**), review the proposed diff, and click **Apply** to save or **Discard** to cancel. Click **Play** to test your saved scene.

For free-form descriptions outside these patterns, connect [ChatGPT, Claude, or Gemini](CP10-AI.md) or a [local model](MODELS.md) in **AI setup**.

## Additional command sets

- **Objects and rooms**: see [Place and edit objects](ROOMS.md) for boxes, handles, and room prompts.
- **Project memory and impact**: try `Remember decision tone: "The storm should feel welcoming."`, `Recall project memory.`, `Trace impact of zones.main.`, or `Review continuity.` on a line by itself, or open **Project -> Tools -> Continuity**. See [project memory](CONTINUITY.md), [bulk edits](SERIES.md), [dependency paths](IMPACT.md), and [rehearsals](REHEARSAL.md).
- **Portable designs, materials, and parts**: try `Import designs from Studio.zip.` from an empty scene, then `Show collision of Arcade.`, `Apply leather material to the trim of Arcade with seed 18 and tiles 3.`, or `Import material from Filigree onto part Inlays of Arcade.` Enter `Open the design workshop.` or open **Project -> Tools -> Asset library** to inspect parts in 3D, or build assemblies with `Build a design named Stool at (3, 4) by stacking four slim trim boxes named Legs then a wide body box named Seat.` and `Create 12 copies of Stool named Row at (-6, -6) in 4 columns spaced 3 meters with seed 8.` See [portable designs](PORTABLE.md), [material commands](COATING_ENGLISH.md), [fitted collision](FITTED.md), [workshop](ASSEMBLY_STUDIO.md), and [named part instructions](ASSEMBLY_ENGLISH.md).
- **Expressions and performance**: set actor moods (`neutral`, `happy`, `sad`, `angry`, `surprised`, `worried`, `curious`) with `Make Mira look curious at 55 percent.`, override a line with `Set Signal's expression intensity to 40 percent.`, or restore defaults with `Clear Signal's expression.` Review rigged spoken lines with `Review performance for Signal.` or **Project -> Tools -> Performance review**. See [directing a performance](PERFORMANCE.md), [speech timing](ALIGNMENT.md), and [motion](MOTION.md).
- **Focused editing and world partitions**: enter `Use focused editing.` or open **Project -> Tools -> Focused editor** to work on one object in a large partitioned scene, and `Use full editing.` to return. See [focused editing](FOCUSED_EDITING.md) and [world partitions](WORLD_PARTITIONING.md) (`Show partition stats.`, **Project -> Tools -> World partitions**).
- **Living regions, production assets, campaign tools, terrain, and rules**: see [Living regions](LIVING.md), [Production walkthroughs](PRODUCTION.md), [Campaign tools](CAMPAIGN.md), [World building](WORLD_BUILDING.md) ([terrain](TERRAIN.md), [architecture](ARCHITECTURE.md), [mesh detail](LOD.md), [navigation](NAV_TILES.md)), and rules references for [timed objectives](DEADLINES.md), [character memory](RESIDENTS.md), [trade and crafting](EXCHANGE.md), [faction relations](DIPLOMACY.md), [foot and hand contact](IK.md), and [world facts](SEMANTIC.md).

### Texture streaming commands

In the full editor, paste these lines offline to enable and configure [texture streaming](TEXTURE_STREAMING.md) (each line also works on its own). Enter `Show texture atlas.` or open **Project -> Tools -> Texture atlas** for the Studio meter and shared materials list. `Show texture stats.` toggles the in-game overlay.

```text
Enable texture streaming.
Set the texture budget to 2 MiB.
Set texture resolution to 128 pixels.
Use 4 layers per atlas.
Stream textures within 24 meters.
Upload 1 texture per frame.
Set texture compression to Zstd.
Show texture stats.
```

Use `Use raw textures.` to skip pack compression, `Hide texture stats.` to turn off the overlay, or `Disable texture streaming.` to return to individual finishes.

## Build a puzzle with two connected areas

Start clean with **Project -> New empty scene**, then **Apply**. Paste the block below into the prompt box, preview, and apply. The first goal opens a portal; the second starts once the gate unlocks.

```grove
Name the game "Sun Clock"
Disable combat, inventory, journal and progression
Set the style of main to industrial
Add an oasis zone named Garden
Start in main at (0, 7)
Add a console named Dial at (1, 3)
Add an amber lantern named Prism at (-2, 0)
Add a portal named Lift at (0, -4) to Garden at (0, 7)
Add a sign named Sundial in Garden at (0, 2)
Set the text of Sundial to "The shadow points due north."
Add a goal named Synchronize: interact with Dial then use Prism
Set the label of step 2 of Synchronize to "Light the amber prism"
When Synchronize is complete set signal true
Require signal is true for Lift
Add a goal named Read the Sun [sun]: enter Garden then inspect Sundial
Require signal is true for sun
```

Click **Play** and press **E** at Dial, Prism, Lift, and Sundial in order. Try Lift first to verify the lock.

### Edit goals and optional systems

Use **Enable** or **Disable** with **combat**, **inventory**, **journal**, or **progression**, one at a time or in a list. The first module command saves the current state of unmentioned modules (including states inferred from existing content); later commands alter only the modules you name. Goals that require defeating an enemy need `combat` enabled.

| Event | Target | Example |
| --- | --- | --- |
| Use an object | Prop | `interact with Dial`, `use Prism`, `activate it`, `inspect Sundial` |
| Arrive through a portal | Destination zone | `enter Garden`, `visit Garden` |
| Start a conversation | Actor | `talk to Vale`, `speak with Vale` |
| Take a pickup | Pickup prop | `collect Cache`, `pick up Cache` |
| Win a fight | Enemy | `defeat Sentry` |

Create each target before referencing it. Chain up to 128 steps with `then` or `->`. Only the next matching event advances a goal, and one interaction advances any single goal by at most one step. Starting in a zone does not count as entering it. Plan one-time pickups so players cannot spend them out of order.

| Edit | Example |
| --- | --- |
| Refer to the selected object | `Add an objective called Test: activate it` |
| Replace all steps | `Set steps of Synchronize to use Prism then inspect Dial` |
| Change one step by number | `Set step 2 of Synchronize to use Prism` |
| Change the player-facing label | `Set the label of step 1 of sun to "Take the lift"` |
| Append a step | `Add step to sun: use Sundial` |
| Remove a step | `Remove step 2 from sun` |
| Gate progress | `Require signal is true for sun` |
| Set completion effects | `When sun is complete set daylight true and set clock_ready true` |
| Clear requirements or effects | `Clear requirements for sun`, `Clear effects of sun` |
| Rename or delete a goal | `Rename sun to Solar Time`, `Remove goals.sun` |

Each **Require** or **When** line replaces previous requirements or effects on that goal. Join multiple clauses with **and**. Step labels stay fixed at creation time; if you rename a target, update its step label too.

## From an empty scene to a playable quest

Start a fresh world via **Project -> New empty scene** and **Apply** (export any work you want to keep first). Paste these lines together:

```text
Name the game "The Tollkeeper"
Set the style of main to desert
Set the theme to desert, PS2 graphics, philosophical
Add an industrial zone called Ridge
Start in main at (0, 7)
Add an actor named Vale at (1, 3)
Give Vale the role "Station keeper"
Make Vale say "One spare fuse for my pump, one for yours."
Add a key named Fuse
Add a pickup named Cache at (-2, 2) for 3 fuse
Add a portal named Lift at (0, -6) to Ridge at (0, 6)
Add a portal named Return in Ridge at (0, 10) to main at (0, -3)
Give Vale a fetch quest called First Light for 2 fuse and reward 25 xp
Let Vale unlock Lift in exchange for 1 fuse
```

Click **Play**, face Vale, and press **E**. Accept the job, collect Cache, and speak with Vale again. Turn in two fuses for 25 XP, then trade the last fuse to unlock Lift. Press **J** to open the journal.

The fetch quest creates two stages, gated choices, and a completion line. The exchange appends a choice and adds a flag requirement to Lift. Filter for `first_light`, `vale_intro`, or `lift` in **SCENE** to inspect the created records.

## Edit a single object

Continue in the same scene. Click **+ Object** or include the first line below to create a box (skip line 1 if you already selected an object):

```text
Add an object in main at (4, -2)
Make it a red rusty metal tower named Beacon
Scale it to 1.2
Rotate it by 20 degrees
Move it 2 meters north
Color it #d0813d
Give it a brushed metal texture
Add two red lanterns beside Beacon
Add a small wooden crate named Spares 3 meters behind Beacon
```

Relative placement uses world axes. Two lanterns flank their reference two meters left and right. Phrases like `Move Spares 3 meters east of Beacon` place the object in the reference's zone once; later moves stay independent.

The pronoun `it` refers to the selected record at the start of a request and tracks the last record created or edited in that batch. Use names or IDs when changing multiple records. Renaming updates the display name while keeping the record ID (`object` above). Create pickups and portals with their dedicated commands.

## Write dialogue branches

Run these lines in the same scene to add a faction, a skill check, and a gated console. Speaker lines, player choices, conditions, and effects live as editable records.

```text
Add a faction named Guild
Make Vale a member of Guild
Add a console named Terminal in main at (-3, -1)
Require approval is true for Terminal
Set the text of Terminal to "The reader blinks. No pass."
Add dialogue listing for Terminal: "Ridge shift. Two workers required."
Add a quest named Night Watch [watch]
Add stage ask to watch: "Ask Vale to certify you."
Add final stage approved to watch: "Vale signed the work permit."
Add dialogue offer for Vale: "You worked the pumps before?"
Add dialogue permit for Vale: "Here's my stamp. Keep the keys dry."
Add choice "Are you hiring?" to vale_intro if watch is none then set watch to ask -> offer
Add choice "Will you sign my permit?" to vale_intro if watch is ask -> offer
Add choice "I know the valves." to offer if repair >= 1 and watch is ask then set watch to approved and set approval true and give 1 repair and give 2 rep with Guild and give 20 xp -> permit
Add choice "Later." to offer
Add choice "I'll take the shift." to listing if rep with Guild >= 2 and signed is false then set signed true and give 1 speech
```

The first dialogue line for a speaker becomes its entry point; change it with `Connect Vale to offer`. A choice ends conversation unless you point it to another line with `->`. Create each line before pointing choices at it. Choices reference the line ID even if you edit the text later.

| Condition or effect | Example |
| --- | --- |
| Start only once | `if watch is none then set watch to ask` |
| Require a stage and item | `if watch is ask and have 1 fuse` |
| Require an unset flag | `if signed is false` |
| Skill threshold | `if speech >= 2` |
| Reputation threshold | `if rep with guild >= 1` |
| Pay an item and set a flag | `then take 1 fuse and set power true` |
| Award XP or skills | `then give 10 xp and give 1 combat` |
| Change reputation | `then give -1 rep with guild` |
| Restore health | `then heal 20` |
| Jump to another line | `-> offer` |

Join multiple conditions or effects with `and`; all listed conditions must pass. Add separate choices for alternatives. Skills are `repair`, `speech`, and `combat`. Unset flags evaluate as `false`. Use `none` for an unstarted quest. A new quest without stages gets a provisional `active` stage.

## Populate the next area

```text
Add an actor named Ade Reed [ade] in Ridge at (-2, 3)
Make Ade Reed patrol (-2, 3) and (-5, 1)
Give ade the role "Scout"
Give ade the dialogue "Past this flare, keep low."
Add a weapon called Rifle worth 24
Add an armor called Vest worth 4
Add a healing item called Wrap worth 30
Add a pickup named Armory in main at (-4, 2) for Rifle
Add a pickup named Locker in Ridge at (3, 4) for Vest
Add a drone named Sentry in Ridge at (1, -8)
Set the health of Sentry to 40
Set the range of Sentry to 7
Set the damage of Sentry to 9
Make Sentry drop 1 Wrap
```

For weapons, `worth` sets base damage; for armor, damage reduction; for healing items, restored health. Use `key` and `item` for quest or trade inventory items.

## Common revisions

```text
Set the text of permit to "I vouched for you. Don't make me regret it."
Set stage ask of watch to "Speak to Vale at the station."
Set the description of Ridge to "Wind turbines above a dry valley."
Set the theme notes to "Bright sun overhead. Rust on anything that moves."
Set the voice to wry
Set the mood to noir
Set the graphics to standard
Move Beacon to (6, -2) in main
Rename Beacon to South Tower
Give South Tower a wood texture
Remove its texture
Clear requirements for Terminal
Remove choice "Later." from offer
Remove Locker
```

## Vocabulary and limits

- **World**: zone styles are `empty`, `desert`, `industrial`, and `oasis`. Moods are `neutral`, `desert`, `horror`, `cozy`, `dreamlike`, and `noir`. Graphics modes are `standard`, `ps2`, and `pixel`. Voice and notes accept free text.
- **Scenery**: `box`, `crate`, `rock`, `tree`, `lantern`, `tower`, `house`, `fence`, `sign`, `console`, `sphere`, `barrel`, `bridge`, `antenna`, `cactus`, and `wall`. Use `portal` for zone travel and `pickup` for collectible items.
- **Materials**: combine a tint and finish, as in `Give it a red brick texture`. Built-in finishes are `plain`, `wood`, `stone`, `brick`, `metal`, `rust`, `cloth`, `marble`, and `moss`. Tints accept basic color names or six-digit hex codes.
- **Coordinates**: `(x, z)` in meters from -45 to 45 on each axis by default (up to 1,024 meters with streaming enabled). North decreases Z. Omit coordinates to place in an open cell near the center. Add `in Ridge` to target a specific zone; otherwise Grove uses the selected record's zone or the start zone.
- **Names and IDs**: append `[id]` after a display name to fix its ID; otherwise Grove derives an ID from the name. IDs start with a letter and use letters, digits, or underscores up to 48 characters. Use paths like `props.lift` when names collide. Keep speaker IDs unique across actors and props.
- **Syntax**: quote player choices in double quotes and keep one instruction per line. Avoid IDs containing keywords like `and`, `if`, or `then`, and avoid names with embedded location phrases like `"in Ridge"`. Start comments with `#` on a separate line.
- **Revisions**: fix any rejected line and preview the whole batch again. Remove dependent choices or links before deleting a referenced record. Run **Project -> Tools -> Check routes** and test changes in **Play**.

See [the Last Relay script](../examples/last_relay.txt) for a larger multi-ending example.
