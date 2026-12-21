# Procedural implementation (formerly Walkers)

Part of the [Walkers implementation comparison](../../README.md). This is the self-generated-gait implementation; the captured-motion implementation and the comparison notes live alongside it.

Godot 4 / Blender の再利用可能な人型ロコモーション。

**[日本語ガイド・操作・組み込み・編集手順 → README.ja.md](README.ja.md)**

**[自然な歩行・ジョギングの読み物と参考文献 → docs/gait_reference.ja.md](docs/gait_reference.ja.md)**


- Open `project.godot` in Godot **4.8**, then press **F5**.
- Editable source: [`source/character.blend`](source/character.blend), Blender **5.3.1**.
- [Before/after comparison at 60fps](previews/comparison/index.html).
- Offline motion gallery: [`previews/index.html`](previews/index.html).
- Adult male mannequin; still upright idle; walking and jogging. The demo stays still until movement input. Orbit the camera with right drag; zoom with the wheel. Hold Shift to jog, press R to reset, and F1 for help.
- Pose sheets show one full two-step cycle in a single horizontal row; GIFs are separated by camera view.
- Code: MIT. Character and motion assets: CC0. See [`THIRD_PARTY.md`](THIRD_PARTY.md).
- Status (2026-12-22): the round3-ac candidate (barrier-constrained coupled solving, support_events_42 profile) is adopted as the work base. Quality gates are not all passing yet: gait_support 4 failures, validate_blender 13 failures, pose_search transition slip open; contact_mechanics passes. See [`reports/VALIDATION.md`](reports/VALIDATION.md).

## Reference sources

The locomotion code and motion generation are original to this project. The body base material is MakeHuman / MPFB core assets (CC0), Quaternius Universal Animation Library originals are kept as reference material (CC0), and Fukuchi et al.'s public gait dataset (CC BY 4.0) is used only for independent comparison statistics. No captured-motion data from the sibling implementation is imported. Full record: [`THIRD_PARTY.md`](THIRD_PARTY.md) and the [repository index](../../THIRD_PARTY.md).

