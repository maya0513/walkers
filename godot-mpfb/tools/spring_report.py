#!/usr/bin/env python3
"""髪の揺れ物のON/OFF撮影フレームから画像差分を集計する。

SpringBoneSimulator3Dの結果は骨姿勢ゲッターに反映されず描画側にしか
現れないため、揺れの量は同一シナリオのON/OFF撮影の画素差分で測る。
差分画像はffmpegで作り、キャラクターが写る中央領域だけを数える。

使い方: spring_report.py <on_dir> <off_dir> <capture_stride>
区間境界はdemo/main.gdの揺れ物シナリオ（固定60fps）と対応する。
"""
import collections
import json
import subprocess
import sys
from pathlib import Path

SEGMENTS = [
    ("idle", 0, 120), ("walk", 120, 360), ("run", 360, 600),
    ("stop", 600, 780), ("turn90", 780, 960), ("turn180", 960, 1140),
    ("jump", 1140, 1320), ("crouch", 1320, 1440),
]
# 中央領域（ラベル表示の上部60pxを除く）
CROP = "crop=320:360:320:60"
FRAME_BYTES = 320 * 360
THRESHOLD = 10


def diff_counts(on_dir, off_dir):
    cmd = [
        "ffmpeg", "-nostdin", "-loglevel", "error",
        "-i", str(on_dir / "frame%08d.png"),
        "-i", str(off_dir / "frame%08d.png"),
        "-filter_complex",
        f"[0:v][1:v]blend=all_mode=difference,{CROP},format=gray",
        "-f", "rawvideo", "-",
    ]
    raw = subprocess.run(cmd, capture_output=True, check=True).stdout
    counts = []
    for offset in range(0, len(raw) - FRAME_BYTES + 1, FRAME_BYTES):
        frame = raw[offset:offset + FRAME_BYTES]
        hist = collections.Counter(frame)
        counts.append(sum(n for value, n in hist.items()
                          if value > THRESHOLD))
    return counts


def main():
    on_dir = Path(sys.argv[1])
    off_dir = Path(sys.argv[2])
    stride = int(sys.argv[3])
    per_segment = {name: [] for name, _, _ in SEGMENTS}
    for index, count in enumerate(diff_counts(on_dir, off_dir)):
        physics_frame = index * stride
        segment = next((name for name, lo, hi in SEGMENTS
                        if lo <= physics_frame < hi), None)
        if segment is not None:
            per_segment[segment].append(count)
    out = {}
    for name, values in per_segment.items():
        if values:
            ordered = sorted(values)
            out[name] = {
                "diff_px_median": ordered[len(ordered) // 2],
                "diff_px_max": ordered[-1],
                "frames": len(values),
            }
    print(json.dumps(out, ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
