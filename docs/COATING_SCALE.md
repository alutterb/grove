# Coating and fitted collision at scale

This trial applies materials and collision settings to six custom assemblies using English, then copies each into two grids of 64 variants. There are 774 props in the world, including six original designs. The 384 pairs isolate the effect of sharing assets while testing different geometry seeds.

## Try one object

In a blank project, apply the [Orbit fan design](../addons/grove/patterns/orbit.txt) in English. Then preview and apply the following instructions.

```text
Apply oak material to Orbit with seed 31 and resolution 128 and tiles 2 and rotation 15.
Apply brass material to the trim of Orbit with seed 21 and resolution 64.
Apply steel material to part Blades of Orbit with seed 5 and resolution 128 and relief 0.65 and metallic 0.82 and roughness 0.33 and tint #6688cc.
Use fitted collision for Orbit at near detail.
Exclude part Blades from collision on Orbit.
Create 4 copies of Orbit named Stars at (-9, 6) in 4 columns spaced 6 meters with seed 8.
```

Orbit has an oak base material, brass trim and steel blades. The blades stay visible but never contribute triangles to its fitted collision mesh. The copies inherit these settings. Try a separate revision.

```text
Lock the design of Stars 2.
Apply leather material to part Blades of the Stars collection with seed 91 and resolution 64.
```

The leather replaces steel on Stars 1, 3 and 4. The locked copy and Orbit stay unchanged. Select Stars 3 and use `Use box collision for it.` to restore a single solid box on that object. Undo restores the previous fitted shape and blade exclusion.

## The full measurement

The [scale script](measurements/coating_scale.gd) reuses the [assembly layouts](measurements/assembly_scale.gd) and [mesh test helpers](measurements/atelier_scale.gd). Run it from the project directory with Godot 4.8. It creates and removes a private test project. The final line starts with `COATING_SCALE` and contains JSON.

```sh
godot --headless --fixed-fps 60 --script docs/measurements/coating_scale.gd
```

| Source | Whole object | Trim | Named part | Fitted detail | Excluded part |
| --- | --- | --- | --- | --- | --- |
| [Orbit](../addons/grove/patterns/orbit.txt) | Oak | Brass | Steel blades | Near | Blades |
| [Brass](../addons/grove/patterns/brass.txt) | Slate | Copper | Steel shoe | Mid | Shoe |
| [Bloom](../addons/grove/patterns/bloom.txt) | Ceramic | Brass | Enamel plinth | Far | Plinth |
| [Haven](../addons/grove/patterns/haven.txt) | Concrete | Basalt | Marble pillars | Near | None |
| [Vector](../addons/grove/patterns/vector.txt) | Leather | Brass | Enamel strip | Mid | None |
| [Tide](../addons/grove/patterns/tide.txt) | Linen | Copper | Steel spine | Far | None |

### Reading the results

**Surface integrity.** Every near, mid and far mesh must contain three nonempty surfaces. The test counts triangles directly from visible part types and repetitions, then checks the actual Godot mesh arrays. It also checks bounds, index ranges, finite positions and UV coordinates, unit normals, unit tangents perpendicular to the normals, positive or negative tangent handedness, and nondegenerate geometry and UV triangles.

The script verifies the projected UV at each triangle corner using the authored rotation and tiling. Haven’s pillars also test precedence. The named marble assignment wins over the basalt trim assignment for those pillars, while the other trim pieces keep basalt.

**Material reuse.** Each pattern uses one fixed map recipe across the trial. Every material references an albedo texture, a normal texture and a combined texture with occlusion in red, roughness in green and metallic response in blue. The test checks 36 live texture objects, their dimensions, the material channel assignments, the pre-upload map edges and normal values, and the steel roughness and metallic values. Identical live prop pairs share mesh, material and collision shape resources. Unrelated meshes can bind separate materials that use the same texture objects. The JSON field `twin_materials` measures sharing within each pair. The separate `shared_materials` field counts reuse of a material object from the first matching pattern across unrelated meshes or detail levels. Only the reference pair and the material samples need to stay live together.

**Collision fidelity.** Each detail level is used for 128 distinct variants. Half of all variants have one named part excluded. The test compares every fitted triangle against the matching rendered triangles after filtering the named surface. It checks local coordinates, winding and duplicate counts while allowing different material group order. Collision data is measured once per variant. Both placements of that variant must share the same live shape.

**Revision safety.** After loading the saved world, the script regenerates all detail levels and fitted triangle data, compares geometry fingerprints and checks map reuse. The Stars collection edit changes the blades on 63 unlocked members. The lock protects the remaining member, and all other collections stay unchanged. The test checks that the blade material can change without replacing the collision shape and that the selected box edit can keep the visual mesh. It checks the affected pages, undo, redo and reopening.

**Limits.** This is a headless data and resource test. A count of surfaces is not a frame-time measurement. The trial does not make every prop visible simultaneously, evaluate how a material looks under final lighting or exercise moving bodies against every triangle. Review the intended scenes and target device separately.
