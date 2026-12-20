# Turn game state into a visible material

An object can explain how it works through its color, movement and light. A component can share the same formula across several props while each copy responds to its own parameter values and play history.

## Try it in English

In a separate blank project, paste this block in **English** and preview it. Apply, play and use the sphere three times. On the third interaction the sphere turns green and rises half a unit. The underlying collision stays where it was.

```text
Add a sphere named Signal at (0, 0).
Create component Beacon with parameters target = 3.
Give Beacon a state counter of 0.
When Beacon is used, increase counter by 1.
For Beacon set shader red = counter < target, green = counter >= target, blue = 0, glow = 1.
For Beacon set shader lift = choose(counter >= target, 0.5, 0), roughness = 0.9, metallic = 0.2.
Test Beacon after 2 uses expect counter = 2.
Test Beacon after 3 uses expect counter = 3.
Attach Beacon to props.signal.
```

Try each of the following changes separately.

| English request | Effect |
| --- | --- |
| `Tune target on props.signal to 5.` | Only this sphere now needs five interactions to turn green. |
| `For Beacon set shader blue = 0.2 + 0.2 * sin(time * 4).` | All copies of Beacon gain a pulsating blue channel. |
| `Clear shader for Beacon.` | Restore the ordinary prop appearance while keeping the counter and its tests. |

The two English tests in the example verify the counter. To verify the color, inspect it in Play or run the rendered test below.

## Three materials to try

![Three generated materials on turntables with studio lighting](measurements/07-shader-study.webp)

Each linked file contains one complete request for a new sphere and its material. Use one at a time in **English**. They can coexist in a single world.

| Material | How the pattern works | A second request |
| --- | --- | --- |
| [Tide](measurements/07-Tide.txt) | Two moving waves bend thin turquoise contours. | `Tune rate on props.tideorb to 0.4.` |
| [Flare](measurements/07-Flare.txt) | Moving coordinates displace concentric amber rings. | `Tune contrast on props.flareorb to 1.4.` |
| [Prism](measurements/07-Prism.txt) | Two crossed waves form a purple lattice. | `Tune rate on props.prismorb to 0.4.` |

The [display scene](measurements/component_surface.gd) starts with an empty world, submits the same three requests, then applies the generated programs to dense reference spheres under fixed lighting. Its plinths, orbit rings, camera and labels are separate presentation elements. Ordinary Grove spheres have fewer faces, and their silhouettes and highlights will differ.

## Shader controls

Write a [numeric formula](COMPONENT_FORMULAS.md) for each channel you need. Adding a shader replaces the visible material on eligible meshes. Clearing the shader reveals the previous material. Missing channels use the defaults below.

| Channel | Range | Default |
| --- | --- | --- |
| `red`, `green`, `blue` | Each 0–1 | 1, 1, 1 |
| `glow` | 0–8 times the surface color | 0 |
| `roughness` | 0–1 | 0.65 |
| `metallic` | 0–1 | 0 |
| `lift` | −2 to 2 local units along Y | 0 |

Use `x`, `y` and `z` for the original local mesh coordinates, `u` and `v` for the texture coordinates, or `time` for the renderer’s shared animation clock. The local coordinates are sampled before lift. The shader’s `time` may wrap and will not resume at an exact saved phase. For an animation that should stop and resume with the simulation, advance a state variable during ticks and read that value in the material.

The shader can read component parameters and numeric state. Store a game flag or a distance in component state first if the visual needs it. Emission brightens the object without creating a light that illuminates its neighbors. Lift does not move physics, navigation, the object origin or the point that determines interaction range. Keep large offsets for decorative effects.

## What the engine builds

The renderer compiles the component’s `look` formulas into a Godot spatial shader. It numbers the inputs so user-defined names never become shader instructions. A comment carries the input names encoded in hexadecimal. The generated shader declares uniforms only for referenced inputs. Material instances receive values independently and update only uniforms that changed. A bounded cache of weak references allows visible copies to share a shader program.

Mounting traverses visible and hidden mesh children, including alternate detail levels. Meshes marked `skip_finish` and meshes with any transparent standard surface keep their existing appearance. Applying a shader leaves mesh resources intact. Clearing it restores the previous override and culling margin unless a later edit already replaced them.

## Reproduce the measurements

From the folder containing `project.godot`, run the following commands.

```sh
godot --headless --script tests/component_shader_test.gd
godot --headless --script docs/measurements/component_surface.gd
```

With a working display, run these commands to compare pixels and record a ten-second turntable. The clip uses a 1280 × 800 window at 20 frames a second.

```sh
godot --rendering-method gl_compatibility --script tests/component_shader_test.gd
godot --rendering-method gl_compatibility --resolution 1280x800 --fixed-fps 20 --write-movie study.avi --script docs/measurements/component_surface.gd
```

A Godot 4.8 software OpenGL run passed 72 checks. Of 2,940 sampled pixels inside the first panel, all were red before the update. At their new positions 48 pixels above the originals, all were green afterward. All 2,940 sampled pixels in the neighboring instance stayed unchanged. The probe also checked that a time-driven material changed between frames and that clearing the shader revealed the base material. These are rendering checks. They do not measure frame budgets on a player’s device.
