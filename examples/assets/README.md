# Armillary

`Armillary.glb` is an original Grove example modeled procedurally in Blender 4.3.2 for this project. It contains four tilted orbits, a sun and moons, a stepped plinth and twelve hour markers. The model is decorative. The orbits and celestial bodies are fixed.

The mesh has 2,776 triangles, seven solid-color material groups and authored UVs. Its imported bounds are approximately 1.252 × 1.761 × 1.008 meters. Grove uses one conservative box collider, including the openings between rings.

- SHA-256 of the original binary is `922ea2977202660863e04c80d0592a9ff12ce3ba5860f8344f081c6ffdaa2431`.
- Type `Add an armillary named Orrery at (0, 3)` in English mode or select a solid prop and choose **Attach example armillary**.
- Keep `.gdignore` with the file. Grove reads the GLB bytes directly in the editor and writes validated geometry into the world. The deployed game does not require the original model or Blender.

See [the modeling guide](../../docs/FORGE.md) for the supported import subset and the distinction between file integrity and authorship.
