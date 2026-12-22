# Formulas in a Grove component

Ask for behavior in plain language. The model can propose the formulas. Use them directly when you want an exact rule, or read the preview to check what a request will do.

Imagine a device that counts touches. Every third touch should activate a signal. Its surface should get brighter with each touch and ripple while the signal is active.

| Intent | Formula | Meaning |
| --- | --- | --- |
| Count one more touch, then wrap around | `(count + 1) % 3` | The sequence from zero is 1, 2, 0, 1 … |
| Signal on the touch that wraps the count | `count + 1 == 3` | Uses the count at the start of this event. |
| Gain brightness as the count increases | `0.15 + 0.4 * count` | Outputs 0.15, 0.55 or 0.95. |
| Ripple the surface when the signal is active | `choose(active, 0.08 * sin(tau * u + 3 * time), 0)` | Each cycle takes about 2.1 seconds. |

These are individual right-hand sides. Define `count` and `active` as state variables if you use them. The surface example uses `u` and `time` from the shader context. Choose an appropriate channel such as `lift` for the ripple. Vertex displacement needs mesh vertices and the underlying collision stays put.

## Values and order

A formula produces one number. Comparisons and logic return 1 or 0. Zero is false and any other number is true. Write `true`, `false`, `pi` or `tau` for constants. `tau` is two times pi. Use parentheses to make the intended order clear.

Read this list from highest priority to lowest.

1. Parentheses and function calls
2. Unary `-`, `+`, `not` and `!`
3. `*`, `/` and `%`
4. `+` and `-`
5. `<`, `<=`, `>` and `>=`
6. `==` and `!=`
7. `and` or `&&`
8. `or` or `||`

Binary operators with the same priority group from left to right. Use `low <= x and x < high` for a range. For a fractional threshold, prefer `abs(x - target) < 0.001` over exact equality. Trigonometry uses radians. A decimal point is optional for whole numbers.

## Functions

| Function | Result |
| --- | --- |
| `choose(test, yes, no)` | Select either numeric answer according to the test. |
| `min(a, b)`, `max(a, b)` | Smaller or larger input. |
| `clamp(x, a, b)`, `saturate(x)` | Restrict a value to the interval between two bounds, or between zero and one. |
| `mix(a, b, t)` | Linear interpolation. Values of `t` outside 0–1 extrapolate. |
| `step(edge, x)` | 1 at or above the edge and 0 below it. |
| `smoothstep(a, b, x)` | Smooth transition from 0 to 1. Reversed edges reverse the transition. Equal edges behave like `step`. |
| `abs(x)`, `sign(x)` | Magnitude, or direction expressed as −1, 0 or 1. |
| `floor(x)`, `ceil(x)`, `round(x)` | Round down, up or to the nearest integer. Exact halves round away from zero. |
| `fract(x)`, `mod(x, period)` | Fraction above the floor, or the remainder after floor division. `mod(-1, 3)` is 2. `%` is equivalent. |
| `sqrt(x)`, `pow(x, y)` | Square root or exponentiation. A negative root or a negative base with a fractional exponent returns 0. A zero exponent gives 1. Zero to a negative exponent gives 0. |
| `sin(x)`, `cos(x)`, `length2(x, y)` | Sine, cosine or straight-line distance from the origin in two dimensions. |

A divisor with magnitude below `1e-8` gives 0 for division or modulo. The same tolerance merges nearly equal smoothstep edges. The compiler bounds input values, multiplication, division, sums, differences, interpolation, lengths and powers to ±1 billion. Game state and shader outputs can have narrower channel-specific limits. Rendering uses GPU floating-point precision, so the last digits can differ from gameplay calculations.

## How the two targets work

[The compiler](../runtime/component_formula.gd) parses each expression and emits GDScript for behavior or Godot shader code for appearance. It records the variables read. Unknown names or functions, object access, strings, loops, assignments inside an expression and multiple statements are rejected. The component compiler is not a generic script evaluator. [Game scripts](SCRIPTS.md) have their own checker and compile to GDScript that Grove writes.

Only engine code supplies symbol bindings. Each binding maps a known name to a trusted numeric expression in the target language. Never fill that map with user-supplied source. Include `helpers()` once above generated GDScript methods or `helpers(true)` once above generated shader functions. The same formula can use different engine-owned bindings in the two targets.

The compiler accepts up to 1,024 characters, 192 tokens and 32 nested levels per formula. It emits at most 16,384 characters per expression. Decimal literals may use scientific notation, up to 36 characters, with magnitude 0 or from `1e-12` to `1e9`. Split a complicated design into named state values to make the individual rules easier to test.

Run `godot --headless --script tests/component_formula_test.gd` from the project directory for the GDScript and parser tests. Omit `--headless` on a graphics-enabled desktop to check the spatial shader uniforms too.
