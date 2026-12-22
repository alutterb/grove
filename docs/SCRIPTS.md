# Game scripts

A game script defines game behavior, such as a party of four the player switches between, where a hero who falls stays dead, or a companion who follows the player. The general model can write scripts when its permissions include them. You can read and edit every script in Studio, and the game runs it.

Grove checks a script, then writes its own GDScript for it ([`runtime/script_build.gd`](../runtime/script_build.gd)), which Godot compiles and runs. None of the script's text is in that code. Grove replaces every name, writes every number itself and hands texts over as data. A script can reach only the game state: health, flags, items, XP, the player's position, two kinds of HUD text, and the objects, characters and enemies in the game, by their IDs. It has no way to name a file, the operating system, the network, the editor, a scene node or any other engine object.

## Read and approve a script

When a change adds, changes or removes a script, the review shows a **SCRIPTS** section above **NOT BUILT**. For each new or changed script, the review shows its name, line count, and full source. Select the script to see the events it listens for and what it changes. **Apply** saves the scripts with the rest of the reply, and **Undo** removes them together.

After you apply, the World tree lists every script under **Scripts**. Select one to read it, then click **Edit script**. Change the code in the box below the details and click **Preview edit**. Grove checks your edit the same way it checks the model's scripts. A line it rejects keeps the editor open with the line number. An accepted edit opens the usual review, and **Apply** saves it with undo.

**Check routes** never presses script keys or runs ticks and falls. Click **Play** to try those. Check routes may also report a goal unreachable when a script's `on talk`, `on use`, `on defeat` or `on enter` handler reads flags, items, defeated enemies, health or XP that the route search does not track. Play is unaffected.

## A party of four

```text
var names = ["Mara", "Ilo", "Bren", "Sefa"]
var health = [100, 100, 100, 100]
var alive = [true, true, true, true]
var lead = 0

on key "2":
	switch_to(1)

on fall:
	alive[lead] = false
	health[lead] = 0
	say(names[lead] + " has fallen for good.")
	for i in range(4):
		if alive[i]:
			lead = i
			set_hp(health[i])
			break

func switch_to(i):
	if i == lead or not alive[i]:
		return
	health[lead] = hp()
	lead = i
	set_hp(health[i])
	say(names[i] + " takes the lead.")
```

When every hero has fallen, `on fall` leaves health at 0 and the normal death panel opens. The [game scripts test](../tests/game_scripts_test.gd) builds this game from a mocked one-shot reply and plays it.

## The language

Scripts look like GDScript and use tab or space indentation.

| Part | Forms |
| --- | --- |
| Top level | `var name = value` keeps its value for the whole game and goes into saves. `func name(a, b):` defines a function. `on EVENT:` handles an event. |
| Events | `on start` (a new game), `on tick` (20 times a second during play), `on fall` (health reached 0, from a hit or a script's `set_hp`), `on key "1"`, `on use PROP_ID`, `on talk ACTOR_ID`, `on defeat ENEMY_ID`, `on enter ZONE_ID` (through a portal or `move_to`) |
| Statements | `var`, `=`, `+=`, `-=`, `list[i] = x`, `if`/`elif`/`else`, `for x in list` or `range(n)`, `for key in dictionary` (keys in sorted order, so a loaded game loops the same way), `while`, `break`, `continue`, `return`, `pass`, a call on its own line |
| Values | numbers, `"text"`, `true`, `false`, `[lists]`, `{"key": value}` with text keys |
| Operators | `+ - * / %`, `== != < <= > >=`, `and or not`, `in`, `not in`. `+` joins two lists or two texts. Use `str(n)` to add a number to text. |
| Helpers | `len`, `range`, `min`, `max`, `abs`, `floor`, `ceil`, `round`, `clamp`, `str`, `int` |

Numbers are decimals: `7 / 2` is 3.5 and `int(3.5)` is 3. Lists and dictionaries copy when you assign them or pass them to a function, so changing one copy leaves the other alone. Keys 1 to 9 and the letters b, c, f, h, k, l, m, n, o, p, q, t, u, v, x, y and z are free for scripts. Grove keeps W, A, S, D, E, R, G, I and J for movement and its own panels. The keys in the W, A, S and D positions move the player on every keyboard layout and never run a script. On an AZERTY keyboard those positions type z and q, so `on key "z"` and `on key "q"` cannot run there.

### Game functions

| Function | Result |
| --- | --- |
| `hp()`, `xp()`, `zone()` | The player's health (0 to 100), experience and zone ID |
| `dt()` | Seconds since the last tick, inside `on tick` |
| `flag(id)` | Whether a flag is set |
| `item_count(item_id)`, `defeated(enemy_id)` | Items carried, and whether an enemy is dead |
| `set_hp(n)` | Health, clamped to 0 to 100 |
| `set_flag(id, true)` | Sets or clears a flag, as a dialogue effect does |
| `give(item_id, n)`, `take(item_id, n)` | Adds or removes items. Returns false when the pack is full or holds too few. |
| `add_xp(n)` | Adds experience |
| `move_to(zone_id, x, z)` | Moves the player to a point in a zone. Moving to another zone counts as entering it, as a portal does. |
| `say(text)` | A short HUD message |
| `status(text)` | One HUD line that stays until the script changes it |

`set_hp`, `set_flag`, `add_xp`, `move_to`, `say` and `status` return no value, and neither does a function that reaches its end or a bare `return`. Using such a result, for example in `var x = say("hi")`, stops that script. The rest of the game keeps running. When a handler takes health to 0 with `set_hp`, the `on fall` handlers run after it finishes. A `set_hp(0)` inside `on fall` does not run `on fall` again.

### Objects, characters and enemies

These functions take the ID of any object, character or enemy. If two tables share an ID, write the table too: `actors.guard`, `enemies.guard` or `props.guard`.

| Function | Result |
| --- | --- |
| `where(id)` | A list with its zone ID, x and z. `where("player")` gives the player's. |
| `health(id)` | Its health |
| `move(id, zone_id, x, z)` | Puts it at a point in a zone, at most at the zone's edge |
| `turn(id, degrees)` | Turns it to face a direction |
| `show(id)`, `hide(id)` | Brings it back or takes it away. The player cannot see, touch, use, talk to or fight a hidden thing. |
| `set_color(id, "#rrggbb")` | Changes its color. A color name such as `"gold"` works too. |
| `damage(id, n)`, `heal(id, n)` | Changes its health, between 0 and full |
| `spawn(id, zone_id, x, z)` | Puts a copy at a point in a zone and returns the copy's own ID, which works in every function here |

Only `where`, `health` and `spawn` return a value. Full health is the record's `hp`. Without one it is 40 for an enemy and 100 for an object or a character. An enemy at 0 is defeated as if the player had struck the last blow: it drops its items and `on defeat` runs. Healing does not bring it back. An object or a character at 0 stays where it is, so a script decides what that means.

A copy is visible and has full health, even when the original is hidden or defeated. A script can hide one enemy at the start and copy it for every wave, or hide a pickup and copy it where an enemy falls.

`on use`, `on talk` and `on defeat` name the original and run for its copies as well. A goal counts only the original. A copy of a character has no patrol, schedule or memory, and a copy of an object has no [component](COMPONENTS.md) or trading station. The compass does not point through a copied portal, or one that a script moved to another zone.

A character stays where a script puts them. A short move is drawn as walking and a long one as a jump, so a companion takes a small step on every tick:

```text
on tick:
	var me = where("ilo")
	var you = where("player")
	var x = you[1] - me[1]
	var z = you[2] - me[2]
	var far = max(abs(x), abs(z))
	if me[0] != you[0]:
		move("ilo", you[0], you[1], you[2])
	elif far > 2:
		move("ilo", you[0], me[1] + x / far * 4 * dt(), me[2] + z / far * 4 * dt())
```

An enemy keeps fighting from its new place. Other enemies and simulated characters walk around an object a script puts in their way, and through a doorway it opens. A character or an enemy a script moves stands on the ground, not on a raised floor. An object keeps its height. A Godot scene, or a model imported with its own colors, keeps them when a script recolors it.

All of this belongs to one play session. The records in your project never change. Leaving a zone and coming back keeps every change, a save stores them, and a new game starts without them.

When no object, character or enemy has the ID, or no zone does, nothing happens and the script goes on. Grove shows the script, the line and the ID like any other script error.

## Limits

Grove parses scripts in model replies, manual edits and loaded worlds. A handler can name a record that does not exist. That handler has no matching event until the record exists. Script syntax, allowed calls and execution budgets still apply.

- Blocks nest at most 8 deep and expressions nest at most 20 deep.
- One function or event has at most 1,000 variables, its parameters included.
- One event may run at most 20,000 steps, and functions call each other at most 16 deep.
- A list or dictionary holds at most 256 values, counted through nested ones, and nests at most 8 deep. Text holds at most 1,000 characters. Numbers, written or computed, stay between -1,000,000,000,000,000 and 1,000,000,000,000,000.

A script that breaks a limit while running, or makes an error such as reading past the end of a list, stops only that script. Grove undoes the changes that script made for the event, and the other scripts and the rest of the game keep running. A message shows the script, line and reason, and the pause screen lists every script error. In Studio, select the script to see the error from the last play. Click **Fix with AI** to send it to the model, or edit the script yourself, then play again.

## Saves and exported games

Each save keeps every script's variables, the HUD status line, and what scripts did to objects, characters and enemies, with every copy. Loading checks that the variable names match the scripts and that each value fits the limits. Changing a script changes the world, so Grove treats saves made before the change the way it treats saves after any other world edit. See [named saves](SAVES.md). Saves cannot carry over an edit that adds or removes a script or changes its variable names. Start a new run after such an edit.

Exported games carry their scripts like every other record, and the files that check, build and run them ship with the game. The exported game checks each script again when it loads.

Run `godot --headless --script tests/script_containment_test.gd` from the project folder for the checks that reject file, OS, network, editor and engine access and stop runaway scripts, and `godot --headless --fixed-fps 60 --script tests/game_scripts_test.gd` for the party game. `tests/script_build_test.gd` checks that the code Grove writes, for hostile and random scripts too, holds only lines from a fixed list. `tests/script_objects_test.gd` covers the functions for objects, characters and enemies, and `tests/script_objects_scene_test.gd` plays them.
