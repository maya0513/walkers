# Captured-motion implementation (formerly Walkers 2)

Part of the [Walkers implementation comparison](../../README.md). This is the captured-motion implementation; the self-generated-gait implementation and the comparison notes live alongside it.

**[日本語ガイド・起動方法](README.ja.md)** · **[GIFと17姿勢パノラマ](previews/index.html)** · **[歩行・ジョギングの読み物](docs/gait_reference.ja.md)**

Open `project.godot` in Godot **4.8**, press **F5**, and move immediately with WASD. Hold Shift to jog; right-drag to orbit; wheel to zoom. No download or mode selection is needed.

Gray adult male mannequin, approximately 1.78 m, 53 bones, 15 captured motions. Native Godot Humanoid retargeting, AnimationTree root motion and TwoBoneIK3D. Bilaterally symmetric loops and mirrored start/stop/turn actions. Jumping, crouching and sitting are outside this revision.

Editable source: `source/character.blend` (Blender **5.3.1**). Reusable component: `addons/walkers2/`. Runtime is offline and does not require Blender or MPFB.

Code MIT; geometry CC0; captured motions CC BY 4.0. See [credits and processing](THIRD_PARTY.md) and [validation](reports/VALIDATION.md).

## Reference sources

The 15 motions come from the 100STYLE Dataset (Mason, Starke, Komura; CC BY 4.0), retargeted and processed as recorded in [`THIRD_PARTY.md`](THIRD_PARTY.md). The body base material is MakeHuman / MPFB core assets (CC0), the finger pose is from Quaternius Universal Animation Library (CC0), and stair traversal uses Stairs Character (MIT, unmodified). The sibling procedural implementation's gait generation is not reused. Summary: the [repository index](../../THIRD_PARTY.md).
