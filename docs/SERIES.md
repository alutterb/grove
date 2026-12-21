# Create and revise a series in English

Use a repeated block to describe a pattern once. Each pass creates ordinary editable records, so you can revise any one of them later. A series adds no persistent generator and imposes no setting, genre or art direction.

## Connect four rooms

In an empty project, open **English**, enter the block below and preview the changes. **Brief** accepts this example too.

```text
For each number from 1 to 4:
    Create an empty scene named Room{n}.
    Add a sign named Marker{n} at (-2, 3).
    Set the text of props.marker{n} to "Room {n}."
End repeat.
Add a portal named Begin in Main at (0, 0) to zones.room1 at (0, 7).
For each number from 2 to 4:
    Add a portal named Door{n} in zones.room{previous} at (0, 0) to zones.room{n} at (0, 7).
    Add a portal named Back{n} in zones.room{n} at (0, 10) to zones.room{previous} at (0, -3).
End repeat.
```

Each new scene becomes the placement context for its own sign. The second block can refer to every destination because all four rooms already exist. The entry from Main is one-way. Each adjacent pair of rooms has a return route.

Apply the proposal. Now try a smaller revision.

```text
For each number from 2 to 4:
    Set the text of props.marker{n} to "You have just left room {previous}."
End repeat.
Set the text of props.marker3 to "The third room remembers you."
```

Room 1 keeps its original sign. Room 3 receives a special line because the last edit targets that individual record. The earlier series is never replayed automatically. Use **Undo** to reverse the whole revision. For values that should follow a source across future changes, see [facts and bindings](LORE.md).

## Create a named cast

On a fresh project, create three speakers with separate dialogue and consequences.

```text
For each name in Aspen, Willow, Orchid:
    Add an actor named {name} at ({n}, 2).
    Add a line named Greeting{n} for {name}: "Welcome, {name}. Room {n} is open."
    Add a choice "Go on." to dialogue.greeting{n} then set visited{n} true.
End repeat.
```

The first speaker is Aspen. Their choice sets `visited1`. Willow and Orchid independently set `visited2` and `visited3`. You can also give each actor a specific role, or change one branch later in the regular editor.

## Choose a step or use names

Start and end the block on their own lines. The final period in `End repeat.` is optional. Use one instruction per line for compatibility with both **English** and **Brief**. An optional positive step follows `by`. The end value is included when a step lands exactly on it.

| Header | Values of `{n}` | Other substitutions |
| --- | --- | --- |
| `For each number from 1 to 4:` | 1, 2, 3, 4 | `{previous}` starts at 0 and `{next}` ends at 5 |
| `For each number from -6 to 6 by 3:` | −6, −3, 0, 3, 6 | `{index}` counts from 1 through 5 |
| `For each number from 8 to 1 by 2:` | 8, 6, 4, 2 | The first `{previous}` is 10 and the first `{next}` is 6 |
| `For each name in "Red Peak", "Blue Sea":` | 1, 2 | `{name}` gives Red Peak, then Blue Sea |

The neighbor tokens follow the signed step even at the first and last entries. They produce numbers and do not check whether those records exist. In a name series the neighbors are numeric positions. Use a stable ID for names with punctuation or non-Latin characters, such as `Add a sign named "{name}" [entry_{index}] at ({n}, 1).` Each name in the list must be unique ignoring case and may use letters, digits, spaces, underscores, apostrophes or hyphens. Names start with a letter or digit and may contain up to 80 characters. Quotes are optional around list entries. Commas separate names.

Only the lowercase tokens shown here are expanded. A lore binding such as `"Entry {n} at {value}."` keeps `{value}` for the fact system. Use `{name}` only in named blocks. Expanded text follows the ordinary language rules, including inside quotes. Expressions and nested repeats are unsupported. Multiple separate blocks in one request run in order.

## Keep large changes reviewable

- The English compiler accepts up to 2,048 edits per proposal. A single instruction can use several operations. For example, creating a line for an actor can also patch its dialogue link.
- **English** accepts up to 2,048 expanded instruction lines, 8,192 characters per line and 131,072 characters overall. **Brief** retains its 32,768-character, 128-sentence and four-route-instruction limits. Both use the same English expansion.
- Instructions use the latest draft. A duplicate ID, unknown destination, incomplete block or invalid edit fails the proposal without publishing a partial batch. English errors identify the original source line and repeat value when the compiler reports the issue on a specific line.
- Use exact paths such as `zones.room{n}` and `props.marker{n}` to avoid scanning large tables by display name. Keep transformations and attachments in independent revisions if you want separate undo steps.

Run `godot --headless --script tests/series_test.gd` from the project folder. The test creates 200 scenes, each with an actor, a line, a choice and a sign. It checks placement, speaker identity and distinct flag effects for all 200 iterations. The separate four-room case checks navigation links in both directions.
