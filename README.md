# Walkers

Reusable humanoid locomotion for Godot 4 / Blender, developed as several
implementations side by side so their approaches can be compared.

**[日本語ガイド → README.ja.md](README.ja.md)** ·
**[Licenses and provenance index → THIRD_PARTY.md](THIRD_PARTY.md)**

## Implementations

| Implementation | Former name | Approach | Status |
|---|---|---|---|
| [`implementations/procedural/`](implementations/procedural/README.md) | `walkers` | Self-generated gait: pose search, stride and cadence correction, foot inertialization, and grounding IK, with motions authored in Blender | Walking/jogging reconstruction in progress; motion-quality checks do not all pass yet |
| [`implementations/captured-motion/`](implementations/captured-motion/README.md) | `walkers2` | Captured motions (100STYLE) retargeted onto a gray mannequin, using Godot's AnimationTree root motion and TwoBoneIK3D | Complete enough to ship as an addon; full check suite passes |

Each implementation is a self-contained Godot project. Open its
`project.godot` in Godot **4.8** and press **F5** to run its demo.
Editable Blender sources (Blender **5.3.1**) live in each implementation's
`source/` directory, and the reusable component of each is its `addons/`
folder, copied to the same `res://addons/...` location in a game project.
New implementations go in as siblings under `implementations/`.

## Comparison

Notes and measurements comparing the implementations live in
[`comparison/`](comparison/WALKERS2_COMPARISON.ja.md), including the
re-measurement script `comparison/compare_locomotion_projects.py`.

Reading material on natural walking and jogging, with references, is kept
per implementation because the two editions differ:
[procedural edition](implementations/procedural/docs/gait_reference.ja.md)
and
[captured-motion edition](implementations/captured-motion/docs/gait_reference.ja.md).

## Reference sources and licenses

What is self-made, what comes from open assets, and what is reference-only
differs per implementation. The summary is in
[`THIRD_PARTY.md`](THIRD_PARTY.md); the full record of materials, versions,
and hashes is each implementation's own `THIRD_PARTY.md`.

| Source | Procedural | Captured-motion | License |
|---|---|---|---|
| MakeHuman / MPFB core body, rig, weights | Base body material | Base body material | CC0 1.0 |
| Quaternius Universal Animation Library | Reference originals kept in `source/third_party/`; current motion curves authored anew | Finger pose only | CC0 1.0 |
| 100STYLE Dataset (Mason, Starke, Komura) | Comparison only; no motion data imported | Source of the 15 captured motions | CC BY 4.0 |
| Fukuchi et al. public gait dataset | Independent comparison statistics only | — | CC BY 4.0 |
| Stairs Character (Andicraft) | — | Stair traversal component, unmodified | MIT |
| Gait literature and videos | Reference only, linked not bundled | Reference only, linked not bundled | Respective owners |
| Godot / Blender | Engine and authoring tool | Engine and authoring tool | MIT / GPL (tools only) |

Code in both implementations is MIT. Procedural character and motion assets
are CC0; captured-motion geometry is CC0 and its motions are CC BY 4.0, so
the credit in `implementations/captured-motion/addons/walkers2/assets/CREDITS.md`
must stay with any game using it.
