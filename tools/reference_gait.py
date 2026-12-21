#!/usr/bin/env python3
"""Independent descriptive gait statistics; never imported by motion generation.

CC BY source signals stay in the ignored cache. No sampled trajectories are
written to the report: it contains cohort/event summaries and provenance only.
Run with --fetch once; subsequent runs need no network access.
"""
from __future__ import annotations

import argparse
from collections import Counter
import concurrent.futures
import csv
import hashlib
import io
import json
import math
from pathlib import Path
import statistics
import struct
import time
import urllib.request
import zlib

ROOT = Path(__file__).resolve().parents[1]


def sha(data):
    return hashlib.sha256(data).hexdigest()


def retrieve(url, byte_range=None):
    headers = {"User-Agent": "Walkers-independent-gait-review/1.0"}
    if byte_range:
        headers["Range"] = byte_range
    for attempt in range(4):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=60) as r:
                if byte_range and r.status != 206:
                    raise ValueError("Server did not honor range; refusing full archive download")
                return r.read()
        except Exception:
            if attempt == 3:
                raise
            time.sleep(attempt + 1)


def cached(cache, name, fetch, getter):
    p = cache / name
    if not p.exists():
        if not fetch:
            raise FileNotFoundError(f"{p}: run with --fetch to obtain the independent reference")
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_bytes(getter())
    return p.read_bytes()


def rows(data, delimiter="\t"):
    return list(csv.DictReader(io.StringIO(data.decode("utf-8-sig")), delimiter=delimiter))


def distribution(values):
    s = sorted(float(v) for v in values)
    if not s or not all(math.isfinite(x) for x in s):
        raise ValueError("Empty or non-finite reference distribution")
    def percentile(p):
        x = (len(s) - 1) * p
        a = int(x)
        return s[a] + (s[min(a + 1, len(s) - 1)] - s[a]) * (x - a)
    return {"n": len(s), "min": min(s), "p05": percentile(.05), "median": statistics.median(s),
            "p95": percentile(.95), "max": max(s), "mean": statistics.mean(s)}


def zip_entries(data):
    result = []
    p = 0
    while (p := data.find(b"PK\x01\x02", p)) >= 0:
        h = struct.unpack_from("<4s6H3I5H2I", data, p)
        n, x, c = h[10:13]
        result.append({"name": data[p+46:p+46+n].decode("utf-8"), "compression": h[4],
                       "crc32": h[7], "compressed_size": h[8], "size": h[9], "offset": h[-1]})
        p += 46 + n + x + c
    e = data.rfind(b"PK\x05\x06")
    if e < 0 or len(result) != struct.unpack_from("<H", data, e+10)[0]:
        raise ValueError("Incomplete ZIP central directory")
    return result


def zip_member(url, e):
    o = e["offset"]
    b = retrieve(url, f"bytes={o}-{o+e['compressed_size']+4095}")
    h = struct.unpack_from("<4s5H3I2H", b)
    if h[0] != b"PK\x03\x04":
        raise ValueError("Bad ZIP local header")
    start = 30 + h[-2] + h[-1]
    packed = b[start:start+e["compressed_size"]]
    d = zlib.decompress(packed, -15) if e["compression"] == 8 else packed
    if len(d) != e["size"] or zlib.crc32(d) != e["crc32"]:
        raise ValueError("ZIP member integrity failure")
    return d


def direct_file(cache, item, fetch):
    # Different Figshare file IDs can share a filename within the same version.
    data = cached(cache, f"{item['id']}_{item['name']}", fetch, lambda: retrieve(item["download_url"]))
    if len(data) != item["size"] or hashlib.md5(data).hexdigest() != item["computed_md5"]:
        raise ValueError(f"Figshare integrity mismatch: {item['name']}")
    return data


def load_sources(cache, fetch):
    specs = {4543435: 5, 5722711: 6}
    source = {}
    provenance = []
    for ident, version in specs.items():
        url = f"https://api.figshare.com/v2/articles/{ident}/versions/{version}"
        data = cached(cache, f"{ident}_v{version}.json", fetch, lambda url=url: retrieve(url))
        a = json.loads(data)
        if a["version"] != version or a["license"]["name"] != "CC BY 4.0":
            raise ValueError("Unexpected source version or license")
        source[ident] = a
        provenance.append({"article_id": ident, "version": version, "api_url": url,
                           "metadata_sha256": sha(data), "license": a["license"], "title": a["title"]})
    return source, provenance


def collect(cache, fetch):
    sources, provenance = load_sources(cache, fetch)
    run = sources[4543435]
    # The 2017 publication's 28 participants; v5 additions 29..39 are excluded.
    requested = [next(f for f in run["files"] if f["name"] == f"RBDS{i:03d}processed.txt") for i in range(1, 29)]
    requested += [next(f for f in run["files"] if f["name"] == f"RBDS{i:03d}runT{speed}forces.txt")
                  for i in range(1, 29) for speed in [25, 35]]
    info_file = next(f for f in reversed(run["files"]) if f["name"] == "RBDSinfo.txt")
    info_bytes = direct_file(cache, info_file, fetch)
    info = rows(info_bytes)
    run_meta = {int(r["Subject"]): r for r in info}
    files = [{"name": info_file["name"], "file_id": info_file["id"], "bytes": len(info_bytes),
              "sha256": sha(info_bytes), "download_url": info_file["download_url"]}]
    def read_run(item):
        data = direct_file(cache, item, fetch)
        return item, data
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        run_data = list(pool.map(read_run, requested))
    for item, data in run_data:
        files.append({"name": item["name"], "file_id": item["id"], "bytes": len(data),
                      "sha256": sha(data), "download_url": item["download_url"]})
    walk = sources[5722711]
    meta_item = next(f for f in walk["files"] if f["name"] == "WBDSinfo.csv")
    data = direct_file(cache, meta_item, fetch)
    files.append({"name": meta_item["name"], "file_id": meta_item["id"], "bytes": len(data), "sha256": sha(data)})
    metadata = rows(data, ",")
    archive = next(f for f in walk["files"] if f["name"] == "WBDSascii.zip")
    tail = cached(cache, "walking_v6_zip_tail.bin", fetch, lambda: retrieve(archive["download_url"], "bytes=-1000000"))
    entries = zip_entries(tail)
    by_name = {Path(e["name"]).name: e for e in entries}
    trials = []
    for i in range(1, 25):
        candidates = [r for r in metadata if int(r["Subject"]) == i and r["FileName"].endswith("mkr.txt")
                      and "walkT" in r["FileName"] and r["TreadHands"] == "No"
                      and r["GaitSpeed(m/s)"] != "--"]
        trial = min(candidates, key=lambda r: abs(float(r["GaitSpeed(m/s)"]) - 1.4))
        trials.append(trial)
    requests = [(t, suffix, by_name[t["FileName"].replace("mkr.txt", suffix+".txt")]) for t in trials for suffix in ["ang", "knt", "grf"]]
    def read_walk(req):
        t, suffix, entry = req
        data = cached(cache, Path(entry["name"]).name, fetch, lambda: zip_member(archive["download_url"], entry))
        if len(data) != entry["size"] or zlib.crc32(data) != entry["crc32"]:
            raise ValueError(f"Cached ZIP member mismatch: {entry['name']}")
        return t, suffix, entry, data
    with concurrent.futures.ThreadPoolExecutor(max_workers=4) as pool:
        walk_data = list(pool.map(read_walk, requests))
    for _, _, e, data in walk_data:
        files.append({"name": e["name"], "bytes": len(data), "sha256": sha(data), "crc32": e["crc32"],
                      "archive_file_id": archive["id"], "archive_md5": archive["computed_md5"]})
    return provenance, files, run_meta, run_data, trials, walk_data


def contact_intervals(force, threshold, sample_rate=300):
    """Raw-force threshold crossings, with <=2-sample noise gaps bridged.

    Return complete intervals only: truncated initial/final footfalls are omitted.
    The crossing is linearly interpolated between adjacent force samples.
    """
    force = [float(x) for x in force]
    if not all(math.isfinite(x) for x in force):
        raise ValueError("Non-finite raw ground reaction force")
    mask = [x > threshold for x in force]
    for i in range(1, len(mask)-2):
        if mask[i-1] and not mask[i] and (mask[i+1] or (not mask[i+1] and mask[i+2])):
            mask[i] = True
    intervals = []
    start = 0 if mask[0] else None
    def crossing(i):
        a, b = force[i-1], force[i]
        return (i-1 + (threshold-a)/(b-a)) / sample_rate if a != b else i/sample_rate
    for i in range(1, len(mask)):
        if mask[i] and not mask[i-1]:
            start = i
        elif not mask[i] and mask[i-1]:
            if start and i-start >= .1*sample_rate:
                intervals.append((crossing(start), crossing(i), max(force[start:i])))
            start = None
    return intervals


def temporal_metrics(raw, running, mass, threshold=20):
    if [float(r["Time"]) for r in raw] != list(range(1, len(raw)+1)):
        raise ValueError("Raw-force Time must be consecutive sample numbers (300 Hz), not seconds")
    columns = ["Fy"] if running else ["Fy1", "Fy2"]
    mean_force_bw = statistics.mean(sum(float(r[c]) for c in columns) for r in raw)/(mass*9.81)
    if not .85 < mean_force_bw < 1.15:
        raise ValueError(f"Mean vertical force does not support stated body mass: {mean_force_bw} BW")
    durations, cycles, fractions, peaks = [], [], [], []
    interval_count = 0
    for col in columns:
        intervals = contact_intervals([r[col] for r in raw], threshold)
        intervals = [v for v in intervals if v[2] > .5*mass*9.81]
        interval_count += len(intervals)
        for a, b in zip(intervals, intervals[1:]):
            stride = (b[0]-a[0])*(2 if running else 1)
            duration = a[1]-a[0]
            if not (.5 < stride < 2 and .15 < duration < stride):
                raise ValueError(f"Implausible raw-force event spacing: {duration}, {stride}")
            durations.append(duration)
            cycles.append(stride)
            fractions.append(duration/stride)
            peaks.append(a[2]/(mass*9.81))
    if len(cycles) < 10:
        raise ValueError(f"Too few complete force-derived strides: {len(cycles)}")
    period = statistics.median(cycles)
    return {"contact_duration_s": statistics.median(durations), "cycle_duration_s": period,
            "cadence_steps_min": 120/period, "duty_fraction": statistics.median(fractions),
            "peak_vertical_force_bw": statistics.median(peaks), "mean_vertical_force_bw": mean_force_bw,
            "complete_contact_count": interval_count}


def joint_metrics(angle_rows, force_rows, side, speed, mass, running):
    if len(angle_rows) != 101 or len(force_rows) != 101:
        raise ValueError("Expected the published 101-point normalized gait cycle")
    phase = [float(r["PercGcycle" if running else "Time"]) for r in angle_rows]
    if phase != list(range(101)):
        raise ValueError("Unexpected normalized cycle phase")
    force_col = f"{side}grfY{speed}" if running else f"{side}GRFY"
    force = [float(r[force_col]) for r in force_rows]
    # In the running processed export forces are NaN outside the support phase;
    # these are never interpreted as measured zeros or used for timing in seconds.
    support = [i for i in range(85) if math.isfinite(force[i]) and force[i] > 20/mass]
    if not support or max(support) < 20:
        raise ValueError("No plausible normalized support interval")
    first, last = min(support), max(support)
    peak = max(support, key=lambda i: force[i])
    result = {}
    for joint in ["hip", "knee", "ankle"]:
        col = f"{side}{joint}AngZ{speed}" if running else f"{side}{joint.title()}AngleZ"
        a = [float(r[col]) for r in angle_rows]
        if not all(math.isfinite(v) for v in a):
            raise ValueError(f"Missing joint angle: {col}")
        si = max(support, key=lambda i: a[i])
        result[f"{joint}_support_max_deg"] = a[si]
        result[f"{joint}_support_min_deg"] = min(a[i] for i in support)
        result[f"{joint}_support_max_phase_pct"] = float(si)
        result[f"{joint}_at_half_support_deg"] = a[round((first+last)/2)]
        result[f"{joint}_at_peak_vertical_force_deg"] = a[peak]
        result[f"{joint}_cycle_max_deg"] = max(a)
        result[f"{joint}_cycle_max_phase_pct"] = float(a.index(max(a)))
        if joint == "knee":
            loading = [i for i in support if i <= 25]
            result["knee_loading_0_25pct_max_deg"] = max(a[i] for i in loading)
            result["knee_at_cycle_25pct_deg"] = a[25]
            result["knee_at_cycle_30pct_deg"] = a[30]
    result["normalized_support_last_sample_pct"] = float(last)
    result["peak_vertical_force_phase_pct"] = float(peak)
    return result


def analyze(provenance, files, run_meta, run_data, trials, walk_data):
    data_by_name = {item["name"]: rows(d) for item, d in run_data}
    groups = {}
    for speed in [25, 35]:
        participants = []
        temporal_sensitivity = {str(t): [] for t in [10, 20, 30]}
        for ident in range(1, 29):
            meta = run_meta[ident]
            mass = float(meta["Mass"])
            normalized = data_by_name[f"RBDS{ident:03d}processed.txt"]
            paired = [joint_metrics(normalized, normalized, side, speed, mass, True) for side in ["R", "L"]]
            # Average left/right per person before cohort statistics, so the
            # sample unit remains the participant, not 56 independent legs.
            metrics = {k: statistics.mean(p[k] for p in paired) for k in paired[0]}
            raw = data_by_name[f"RBDS{ident:03d}runT{speed}forces.txt"]
            for t in [10, 20, 30]:
                tm = temporal_metrics(raw, True, mass, t)
                temporal_sensitivity[str(t)].append(tm["duty_fraction"])
                if t == 20:
                    metrics.update({k: v for k, v in tm.items() if k != "complete_contact_count"})
            participants.append(metrics)
        groups[f"running_{speed/10:.1f}_mps"] = {
            "participant_count": 28, "participant_ids": list(range(1, 29)), "speed_mps": speed/10,
            "foot_strike_recorded_leg_counts": dict(Counter(run_meta[i][f"{side}FSI{speed}"] for i in range(1, 29) for side in ["R", "L"])),
            "statistics": {k: distribution(p[k] for p in participants) for k in participants[0]},
            "duty_fraction_force_threshold_sensitivity": {k: distribution(v) for k, v in temporal_sensitivity.items()}}
    selected = []
    participants = []
    temporal_sensitivity = {str(t): [] for t in [10, 20, 30]}
    walk_by_subject = {}
    for trial, suffix, _, d in walk_data:
        walk_by_subject.setdefault(int(trial["Subject"]), {})[suffix] = rows(d)
    for trial in trials:
        ident = int(trial["Subject"])
        mass = float(trial["Mass"])
        d = walk_by_subject[ident]
        paired = [joint_metrics(d["ang"], d["knt"], side, None, mass, False) for side in ["R", "L"]]
        metrics = {k: statistics.mean(p[k] for p in paired) for k in paired[0]}
        for threshold in [10, 20, 30]:
            temporal = temporal_metrics(d["grf"], False, mass, threshold)
            temporal_sensitivity[str(threshold)].append(temporal["duty_fraction"])
            if threshold == 20:
                metrics.update({k: v for k, v in temporal.items() if k != "complete_contact_count"})
        participants.append(metrics)
        selected.append({"participant": ident, "age": int(trial["Age"]), "sex": trial["Gender"],
                         "speed_mps": float(trial["GaitSpeed(m/s)"]), "trial": trial["FileName"].replace("mkr.txt", ""),
                         "hands": trial["TreadHands"]})
    groups["walking_nearest_1.4_mps"] = {"participant_count": 24, "cohort": "Original publication young participants 01..24",
        "selection": "Nearest treadmill speed to 1.4 m/s per participant, no handrail holding; no cross-speed curve interpolation",
        "selected_trials": selected, "speed_mps": distribution(t["speed_mps"] for t in selected),
        "statistics": {k: distribution(p[k] for p in participants) for k in participants[0]},
        "duty_fraction_force_threshold_sensitivity": {k: distribution(v) for k, v in temporal_sensitivity.items()}}
    return {"schema": 1, "status": "pass", "analysis_script_sha256": sha(Path(__file__).read_bytes()),
        "purpose": "Independent descriptive validation; no trajectories supplied to animation generation",
        "license_separation": "Source signals CC BY 4.0, retained only in ignored cache; report gives attributed summary statistics, not CC0 source assets",
        "source_articles": provenance, "source_files": files, "method": {
            "angles": "Published distal-relative-to-proximal Z-X-Y Cardan convention. Z sagittal: hip/knee flexion positive, ankle dorsiflexion positive. Degrees; anatomical segment definitions differ from a display-bone bend.",
            "phase": "Each side independently normalized from its own initial contact to next initial contact, 101 points 0..100%. No absolute bilateral phase inferred from paired columns.",
            "normalized_support": "Finite vertical GRF Y >20 N / participant mass in kg; last sample restricted before 85% cycle. NaN running kinetics are excluded, not imputed as measured zeros. Temporal results use raw force instead.",
            "temporal": "Raw lab vertical force Fy (running) or Fy1/Fy2 (walking), N, sampled 300 Hz per original acquisition methods. Verify consecutive sample-number Time column and mean sum vertical force within 0.85..1.15 BW. 20 N crossing, linear interpolation, <=2-sample noise gaps bridged; truncate boundary footfalls; minimum .1 s and peak >0.5 BW. Running one-belt successive contacts alternate feet, stride=2*contact-onset interval. Walking same-plate successive contacts define stride. 10/30 N sensitivity is reported separately.",
            "aggregation": "Median complete footfalls within trial; mean left/right angle event values per participant; then unweighted participant distribution. p05/p95 use linear interpolation of sorted participant values, not clinical tolerance limits.",
            "half_support": "Halfway through thresholded normalized support, not the instant a hip, head or center of mass passes vertically over a sole support point.",
            "limitations": ["No full-body center of mass, head trajectories, individual spinal motion, or foot-support-point passage measured by these processed lower-limb signals.",
                "2.8 m/s is bracketed by 2.5 and 3.5 m/s running conditions; do not claim a directly measured 2.8 m/s cohort or a unique ideal style.",
                "Running cohorts mix rearfoot, midfoot and forefoot strikes, with counts reported. Whole-cohort timing and angles are not midfoot-strike-specific prescriptions.",
                "Walking uses the nearest measured speed per person; actual speeds and selection are listed. Treadmill, shoes and marker model differ from a barefoot game mannequin.",
                "Statistics are independent comparisons. Generation must not import, fit to or retarget recorded trajectories; authored character assets retain CC0.",
                "Bath 01341 remains documentary context only: +1% nominal flat slope, no head markers, raw force calibration required; no Bath force or pose statistics claimed here."]},
        "groups": groups}


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--fetch", action="store_true")
    p.add_argument("--cache", type=Path, default=ROOT / ".cache/gait_reference")
    p.add_argument("--output", type=Path, default=ROOT / "reports/gait_reference_metrics.json")
    p.add_argument("--check", action="store_true", help="Recompute from cached originals and compare with the report, without rewriting it")
    args = p.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    provenance, files, run_meta, run_data, trials, walk_data = collect(args.cache, args.fetch)
    result = analyze(provenance, files, run_meta, run_data, trials, walk_data)
    if args.check:
        if json.loads(args.output.read_text()) != result:
            raise ValueError("Independent reference report differs from its source recomputation")
    else:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"status": "pass", "output": str(args.output), "source_files": len(files)}, ensure_ascii=False))


if __name__ == "__main__":
    main()
