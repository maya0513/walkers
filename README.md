# Walkers

Reusable humanoid locomotion for Godot 4 / Blender, developed as several
implementations side by side so their approaches can be compared.

**[日本語ガイド → README.ja.md](README.ja.md)**

## Implementations

| Implementation | Former name | Approach |
|---|---|---|
| [`implementations/procedural/`](implementations/procedural/README.md) | `walkers` | Self-generated gait: pose search, stride and cadence correction, foot inertialization, and grounding IK, with motions authored in Blender |
| [`implementations/captured-motion/`](implementations/captured-motion/README.md) | `walkers2` | Captured motions (100STYLE) retargeted onto a gray mannequin, using Godot's AnimationTree root motion and TwoBoneIK3D |

Each implementation is a self-contained Godot project. Open its
`project.godot` in Godot **4.7.2** and press **F5** to run its demo.
Editable Blender sources (Blender **5.2.2**) live in each implementation's
`source/` directory, and the reusable component of each is its `addons/`
folder, copied to the same `res://addons/...` location in a game project.

## Comparison

Notes and measurements comparing the implementations live in
[`comparison/`](comparison/WALKERS2_COMPARISON.ja.md).

## Licenses and provenance

Code, asset, and motion licenses differ per implementation. See
[`THIRD_PARTY.md`](THIRD_PARTY.md) for the index, and each implementation's
own `THIRD_PARTY.md` for the full record of materials, versions, and hashes.
