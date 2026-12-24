# Walkers — humanoid model experiments

Experiments toward a humanoid model that can perform basic movements
such as walking, built by trying different implementation patterns on
top of open-source assets and tools. The goal is quality that works
in a game without trouble, with everyday movements first.

**[日本語 → README.ja.md](README.ja.md)** ·
**[Asset and license index → THIRD_PARTY.md](THIRD_PARTY.md)**

## Implementations

Implementations sit at the repository root, named
`<engine>-<main asset or approach>`. Each one is self-contained;
shared documents live in [`docs/`](docs/evaluation.ja.md).

| Implementation | Body | Motion | Control | Status |
|---|---|---|---|---|
| [`godot-100style/`](godot-100style/README.md) | Gray mannequin from MakeHuman / MPFB (adult male, about 1.78 m) | 15 captured clips from 100STYLE | Godot's built-in AnimationTree, Root Motion, and TwoBoneIK3D | Baseline |

Open `godot-100style/project.godot` in Godot **4.8** and press **F5**
to run the demo. Editable Blender data (Blender **5.3.1**) is in the
implementation's `source/`, and the reusable part is in
`addons/godot_100style/`, copied into a game at the same
`res://addons/godot_100style/` location.

## Shared documents

- [Evaluation](docs/evaluation.ja.md) — shared scenario, recording and measurement rules, movement scope (Japanese)
- [Reading natural walking and easy jogging](docs/gait_reference.ja.md) — gait notes and references (Japanese)
- [Conventions](docs/conventions.ja.md) — naming, adding implementations, asset ledger, generated files (Japanese)

## Sources and licenses

What is original, what comes from open assets, and what is reference
only differs per implementation. See [`THIRD_PARTY.md`](THIRD_PARTY.md)
for the summary and each implementation's `THIRD_PARTY.md` for asset,
version, and hash details.

The code is MIT. In `godot-100style` the model shape is CC0 and the
100STYLE-derived motion is CC BY 4.0, so keep the credit in
`godot-100style/addons/godot_100style/assets/CREDITS.md` in any game
that uses it.
