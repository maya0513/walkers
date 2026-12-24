#!/usr/bin/env python3
"""計測結果からreports/の要約を作る。

前提: .cache/convertedへ全クリップ変換済みで、assets/metadata.jsonが
あること。選別クリップの自然速度推定とループ継ぎ目、manifestの
loop申告との食い違いを一覧化する。
"""
import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / ".cache"


def main() -> int:
    analysis = json.loads(subprocess.run(
        [sys.executable, "tools/analyze.py", str(CACHE / "converted"),
         str(CACHE / "upstream" / "static" / "assets" / "manifest.json")],
        cwd=ROOT, check=True, capture_output=True, text=True).stdout)
    metadata = json.loads((ROOT / "assets" / "metadata.json").read_text())

    rows = []
    mismatches = []
    for c in metadata["clips"]:
        a = analysis[c["file"]]
        nat = a["natural_speed"]["speed"] if a["natural_speed"] else None
        rows.append({**c, "natural_speed_mps": nat,
                     "seam_pos_mean_m": a["seam_pos_mean_m"],
                     "seam_pos_max_m": a["seam_pos_max_m"],
                     "seam_vel_mean_mps": a["seam_vel_mean_mps"],
                     "root_displacement_m": a["root_displacement_m"],
                     "foot_min_height_m": a["foot_min_height_m"]})
        if c["loop"] and not c["loop_declared"]:
            mismatches.append(
                f"- {c['file']}: manifestは非ループ申告だが、継ぎ目計測"
                f"（平均{a['seam_pos_mean_m']:.3f}m）に基づきループ運用する")
        if c["loop"] and a["seam_pos_mean_m"] > 0.02:
            mismatches.append(
                f"- {c['file']}: ループ運用だが継ぎ目の関節位置差が大きい"
                f"（平均{a['seam_pos_mean_m']:.3f}m、最大{a['seam_pos_max_m']:.3f}m）")

    reports = ROOT / "reports"
    reports.mkdir(exist_ok=True)
    (reports / "clips.json").write_text(
        json.dumps(rows, ensure_ascii=False, indent=1) + "\n")

    lines = [
        "# 計測要約",
        "",
        "変換済みクリップを前方運動学で計測した結果です。自然速度は接地中の",
        "足の後方速度の中央値による推定で、評価コースの足滑り計測と合わせて",
        "読みます。継ぎ目は先頭・最終フレームの関節位置差です。最終判定は",
        "録画を目で見て行います。",
        "",
        "| クリップ | 役割 | 用途 | 長さ(s) | 自然速度推定(m/s) | 継ぎ目平均(m) | 継ぎ目最大(m) |",
        "|---|---|---|---:|---:|---:|---:|",
    ]
    for r in rows:
        nat = f"{r['natural_speed_mps']:.2f}" if r["natural_speed_mps"] else "—"
        lines.append(
            f"| {r['file']} | {r['role']} | {r['use']} | {r['duration_s']:.2f} "
            f"| {nat} | {r['seam_pos_mean_m']:.3f} | {r['seam_pos_max_m']:.3f} |")
    lines += ["", "## manifestのloop申告との食い違い", ""]
    lines += mismatches or ["- なし"]
    lines.append("")
    (reports / "metrics.md").write_text("\n".join(lines))
    print(f"{len(rows)}件の計測要約をreports/へ書いた")
    return 0


if __name__ == "__main__":
    sys.exit(main())
