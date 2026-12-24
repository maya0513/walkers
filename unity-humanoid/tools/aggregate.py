#!/usr/bin/env python3
"""入力再生CSVを docs/evaluation.md の共通定義で集計する。

主条件（female / speed / ikなし）の要約を reports/replay.json へ書き、
EVAL_SUMMARY 1行と全条件の表を標準出力へ出す。
"""
import csv
import json
import math
import pathlib
import statistics
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CSV_DIR = ROOT / ".cache" / "csv"
DT = 1.0 / 60.0


def load(path):
    with open(path, newline="") as f:
        rows = list(csv.DictReader(f))
    for r in rows:
        for k, v in list(r.items()):
            try:
                r[k] = float(v)
            except ValueError:
                pass
    return rows


def percentile(values, q):
    if not values:
        return None
    s = sorted(values)
    i = min(len(s) - 1, max(0, int(math.ceil(q * len(s))) - 1))
    return s[i]


def speeds(rows):
    """フレームごとの root 水平速度と足水平速度を付ける。"""
    for i, r in enumerate(rows):
        if i == 0:
            r["_speed"] = 0.0
            r["_foot_l_speed"] = 0.0
            r["_foot_r_speed"] = 0.0
            continue
        p = rows[i - 1]
        if r["segment"] != p["segment"]:
            r["_speed"] = 0.0
            r["_foot_l_speed"] = 0.0
            r["_foot_r_speed"] = 0.0
            continue
        r["_speed"] = math.hypot(r["root_x"] - p["root_x"], r["root_z"] - p["root_z"]) / DT
        r["_foot_l_speed"] = math.hypot(r["foot_l_x"] - p["foot_l_x"], r["foot_l_z"] - p["foot_l_z"]) / DT
        r["_foot_r_speed"] = math.hypot(r["foot_r_x"] - p["foot_r_x"], r["foot_r_z"] - p["foot_r_z"]) / DT
    return rows


def segment(rows, name):
    return [r for r in rows if r["segment"] == name]


def foot_slip(rows, seg_name, h0):
    seg = segment(rows, seg_name)
    if not seg:
        return None
    target = seg[0]["target_speed"]
    steady = [r for r in seg if r["seg_time"] >= 1.0]
    if len(steady) < 2:
        return None
    real = math.hypot(
        steady[-1]["root_x"] - steady[0]["root_x"],
        steady[-1]["root_z"] - steady[0]["root_z"],
    ) / (steady[-1]["seg_time"] - steady[0]["seg_time"])
    samples = []
    for r in steady:
        if abs(r["_speed"] - target) > 0.05 * target:
            continue
        if r["foot_l_y"] <= h0 + 0.03:
            samples.append(r["_foot_l_speed"])
        if r["foot_r_y"] <= h0 + 0.03:
            samples.append(r["_foot_r_speed"])
    if len(samples) < 100:
        return {"target": target, "real": real, "n": len(samples), "note": "計測不能（サンプル不足）"}
    med = statistics.median(samples)
    return {
        "target": target,
        "real": real,
        "error_pct": (real - target) / target * 100.0,
        "median": med,
        "p90": percentile(samples, 0.9),
        "ratio": med / real if real else None,
        "n": len(samples),
    }


def response(rows, seg_name):
    seg = segment(rows, seg_name)
    if not seg:
        return None
    target = seg[0]["target_speed"]
    out = {}
    for label, frac in (("t50", 0.5), ("t90", 0.9)):
        hit = next((r["seg_time"] for r in seg if r["_speed"] >= frac * target), None)
        out[label] = hit
    return out


def stop(rows):
    seg = segment(rows, "stop")
    if not seg:
        return None
    need = int(0.25 / DT)
    for i in range(len(seg) - need):
        if all(seg[i + j]["_speed"] < 0.05 for j in range(need)):
            dist = math.hypot(seg[i]["root_x"] - seg[0]["root_x"], seg[i]["root_z"] - seg[0]["root_z"])
            return {"time": seg[i]["seg_time"], "distance": dist}
    return {"time": None, "distance": None}


def turn(rows, seg_name, heading):
    seg = segment(rows, seg_name)
    if not seg:
        return None
    for r in seg:
        diff = abs((r["yaw_deg"] - heading + 180) % 360 - 180)
        if diff < 10:
            return r["seg_time"]
    return None


def summarize(rows):
    speeds(rows)
    idle = [r for r in segment(rows, "idle") if r["seg_time"] >= 0.5]
    h0 = statistics.median([r["foot_l_y"] for r in idle] + [r["foot_r_y"] for r in idle])
    slope = segment(rows, "slope")
    jump = segment(rows, "jump")
    crouch = segment(rows, "crouch")
    return {
        "h0": h0,
        "walk": foot_slip(rows, "walk", h0),
        "run": foot_slip(rows, "run", h0),
        "response_walk": response(rows, "walk"),
        "response_run": response(rows, "run"),
        "stop": stop(rows),
        "turn90": turn(rows, "turn90", -90),
        "turn180": turn(rows, "turn180", 90),
        "course": {
            "slope_max_ground": max((r["ground_y"] for r in slope), default=None),
            "slope_end_ground": slope[-1]["ground_y"] if slope else None,
            "jump_max_y": max((r["root_y"] for r in jump), default=None),
            "crouch_distance": (
                math.hypot(crouch[-1]["root_x"] - crouch[0]["root_x"],
                           crouch[-1]["root_z"] - crouch[0]["root_z"]) if crouch else None
            ),
        },
    }


def fmt(v, digits=3):
    return "—" if v is None else f"{v:.{digits}f}"


def main():
    files = sorted(CSV_DIR.glob("*.csv"))
    if not files:
        print("CSVがありません:", CSV_DIR, file=sys.stderr)
        return 1
    results = {}
    for f in files:
        results[f.stem] = summarize(load(f))

    print("| 条件 | 歩行足滑り中央値 | p90 | n | 走行足滑り中央値 | p90 | n | 歩行実速度 | 走行実速度 | 応答歩行t90 | 応答走行t90 | 停止時間 | 停止距離 | 転換90 | 転換180 |")
    print("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|---|")
    for name, s in results.items():
        w, r = s["walk"] or {}, s["run"] or {}
        print("| " + " | ".join([
            name,
            fmt(w.get("median")), fmt(w.get("p90")), str(w.get("n", "—")),
            fmt(r.get("median")), fmt(r.get("p90")), str(r.get("n", "—")),
            fmt(w.get("real")), fmt(r.get("real")),
            fmt((s["response_walk"] or {}).get("t90")),
            fmt((s["response_run"] or {}).get("t90")),
            fmt((s["stop"] or {}).get("time")), fmt((s["stop"] or {}).get("distance")),
            fmt(s["turn90"]), fmt(s["turn180"]),
        ]) + " |")

    main_key = "female-speed-none"
    summary = {"implementation": "unity-humanoid", "main_condition": main_key,
               "conditions": results}
    out = ROOT / "reports" / "replay.json"
    out.parent.mkdir(exist_ok=True)
    out.write_text(json.dumps(summary, ensure_ascii=False, indent=2) + "\n")
    print("EVAL_SUMMARY " + json.dumps(
        {"implementation": "unity-humanoid", "main": results.get(main_key)},
        ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
