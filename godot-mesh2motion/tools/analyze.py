#!/usr/bin/env python3
"""変換済みクリップGLBを前方運動学で計測する。

各クリップについて、自然速度の推定（接地中の足の後方速度の中央値）と
ループ継ぎ目（先頭・最終フレームの関節位置差と速度不連続）を求める。
入力は変換済みGLBのあるディレクトリとmanifest.json。
結果はJSONで標準出力へ出す。
"""
import json
import math
import struct
import sys
from pathlib import Path

COMP = {5120: ("b", 1), 5121: ("B", 1), 5122: ("h", 2), 5123: ("H", 2),
        5125: ("I", 4), 5126: ("f", 4)}
NCOMP = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}


def load_glb(path):
    data = Path(path).read_bytes()
    if data[:4] != b"glTF":
        raise ValueError(f"GLBではない: {path}")
    jlen = struct.unpack("<I", data[12:16])[0]
    gltf = json.loads(data[20:20 + jlen])
    off = 20 + jlen
    blen = struct.unpack("<I", data[off:off + 4])[0]
    return gltf, data[off + 8:off + 8 + blen]


def accessor(gltf, buf, idx):
    acc = gltf["accessors"][idx]
    view = gltf["bufferViews"][acc["bufferView"]]
    fmt, size = COMP[acc["componentType"]]
    n = NCOMP[acc["type"]]
    stride = view.get("byteStride", size * n)
    start = view.get("byteOffset", 0) + acc.get("byteOffset", 0)
    out = []
    for i in range(acc["count"]):
        vals = struct.unpack_from("<" + fmt * n, buf, start + i * stride)
        if acc.get("normalized"):
            denom = {5120: 127, 5121: 255, 5122: 32767, 5123: 65535}[acc["componentType"]]
            vals = tuple(max(v / denom, -1.0) for v in vals)
        out.append(vals if n > 1 else vals[0])
    return out


def qmul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (aw * bx + ax * bw + ay * bz - az * by,
            aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw,
            aw * bw - ax * bx - ay * by - az * bz)


def qrot(q, v):
    x, y, z, w = q
    tx = 2 * (y * v[2] - z * v[1])
    ty = 2 * (z * v[0] - x * v[2])
    tz = 2 * (x * v[1] - y * v[0])
    return (v[0] + w * tx + (y * tz - z * ty),
            v[1] + w * ty + (z * tx - x * tz),
            v[2] + w * tz + (x * ty - y * tx))


def interp(times, values, t, is_rot):
    if t <= times[0]:
        return values[0]
    if t >= times[-1]:
        return values[-1]
    lo, hi = 0, len(times) - 1
    while hi - lo > 1:
        mid = (lo + hi) // 2
        if times[mid] <= t:
            lo = mid
        else:
            hi = mid
    span = times[hi] - times[lo]
    f = 0.0 if span == 0 else (t - times[lo]) / span
    a, b = values[lo], values[hi]
    if is_rot:
        dot = sum(x * y for x, y in zip(a, b))
        if dot < 0:
            b = tuple(-x for x in b)
            dot = -dot
        if dot > 0.9995:
            r = tuple(a[i] + f * (b[i] - a[i]) for i in range(4))
        else:
            ang = math.acos(dot)
            s = math.sin(ang)
            r = tuple((math.sin((1 - f) * ang) * a[i] +
                       math.sin(f * ang) * b[i]) / s for i in range(4))
        n = math.sqrt(sum(x * x for x in r))
        return tuple(x / n for x in r)
    return tuple(a[i] + f * (b[i] - a[i]) for i in range(len(a)))


class Clip:
    def __init__(self, path):
        self.gltf, buf = load_glb(path)
        self.nodes = self.gltf["nodes"]
        self.names = [n.get("name", "") for n in self.nodes]
        self.parent = {}
        for i, n in enumerate(self.nodes):
            for c in n.get("children", []):
                self.parent[c] = i
        anim = self.gltf["animations"][0]
        self.tracks = {}
        self.duration = 0.0
        for ch in anim["channels"]:
            sampler = anim["samplers"][ch["sampler"]]
            times = accessor(self.gltf, buf, sampler["input"])
            values = accessor(self.gltf, buf, sampler["output"])
            self.tracks[(ch["target"]["node"], ch["target"]["path"])] = (times, values)
            self.duration = max(self.duration, times[-1])

    def local(self, i, t):
        n = self.nodes[i]
        pos = n.get("translation", (0.0, 0.0, 0.0))
        rot = n.get("rotation", (0.0, 0.0, 0.0, 1.0))
        scale = n.get("scale", (1.0, 1.0, 1.0))
        if (i, "translation") in self.tracks:
            pos = interp(*self.tracks[(i, "translation")], t, False)
        if (i, "rotation") in self.tracks:
            rot = interp(*self.tracks[(i, "rotation")], t, True)
        if (i, "scale") in self.tracks:
            scale = interp(*self.tracks[(i, "scale")], t, False)
        return pos, rot, scale

    def world(self, t):
        cache = {}

        def solve(i):
            if i in cache:
                return cache[i]
            pos, rot, scale = self.local(i, t)
            if i in self.parent:
                ppos, prot, pscale = solve(self.parent[i])
                scaled = tuple(pos[k] * pscale[k] for k in range(3))
                r = qrot(prot, scaled)
                wpos = tuple(ppos[k] + r[k] for k in range(3))
                wrot = qmul(prot, rot)
                wscale = tuple(pscale[k] * scale[k] for k in range(3))
            else:
                wpos, wrot, wscale = pos, rot, scale
            cache[i] = (wpos, wrot, wscale)
            return cache[i]

        return [solve(i)[0] for i in range(len(self.nodes))]


def median(vals):
    s = sorted(vals)
    n = len(s)
    return s[n // 2] if n % 2 else (s[n // 2 - 1] + s[n // 2]) / 2


def analyze(path):
    clip = Clip(path)
    dur = clip.duration
    fps = 24
    frames = max(2, round(dur * fps) + 1)
    times = [dur * i / (frames - 1) for i in range(frames)]
    poses = [clip.world(t) for t in times]
    idx = {name: i for i, name in enumerate(clip.names)}
    feet = [idx[n] for n in ("foot_l", "foot_r") if n in idx]
    balls = [idx[n] for n in ("ball_l", "ball_r") if n in idx]
    root = idx.get("root", idx.get("pelvis"))

    # 接地中の足の後方速度。接地は足高が最小近傍で鉛直速度が小さい区間。
    speeds = []
    for f in feet:
        heights = [p[f][1] for p in poses]
        hmin = min(heights)
        for i in range(1, frames - 1):
            dt = times[i + 1] - times[i - 1]
            vy = (poses[i + 1][f][1] - poses[i - 1][f][1]) / dt
            if heights[i] <= hmin + 0.02 and abs(vy) < 0.15:
                vx = (poses[i + 1][f][0] - poses[i - 1][f][0]) / dt
                vz = (poses[i + 1][f][2] - poses[i - 1][f][2]) / dt
                speeds.append((vx, vz))
    natural = None
    if len(speeds) >= 4:
        mx = median([s[0] for s in speeds])
        mz = median([s[1] for s in speeds])
        natural = {"speed": round(math.hypot(mx, mz), 3),
                   "vx": round(mx, 3), "vz": round(mz, 3),
                   "samples": len(speeds)}

    # ループ継ぎ目: 先頭と最終の関節位置差、末尾と先頭の速度差。
    diffs = []
    for i in range(len(clip.nodes)):
        d = math.dist(poses[0][i], poses[-1][i])
        diffs.append(d)
    dt = times[1] - times[0]
    vdiffs = []
    for i in range(len(clip.nodes)):
        v_head = tuple((poses[1][i][k] - poses[0][i][k]) / dt for k in range(3))
        v_tail = tuple((poses[-1][i][k] - poses[-2][i][k]) / dt for k in range(3))
        vdiffs.append(math.dist(v_head, v_tail))
    root_disp = None
    if root is not None:
        d = tuple(poses[-1][root][k] - poses[0][root][k] for k in range(3))
        root_disp = [round(x, 3) for x in d]
    foot_min = min(min(p[f][1] for p in poses) for f in feet + balls) if feet else None
    return {
        "duration": round(dur, 4),
        "natural_speed": natural,
        "seam_pos_mean_m": round(sum(diffs) / len(diffs), 4),
        "seam_pos_max_m": round(max(diffs), 4),
        "seam_vel_mean_mps": round(sum(vdiffs) / len(vdiffs), 3),
        "seam_vel_max_mps": round(max(vdiffs), 3),
        "root_displacement_m": root_disp,
        "foot_min_height_m": round(foot_min, 4) if foot_min is not None else None,
    }


def main():
    anim_dir = Path(sys.argv[1])
    manifest = json.loads(Path(sys.argv[2]).read_text())
    out = {}
    for a in manifest["rigs"]["human"]["animations"]:
        name = Path(a["file"]).name
        path = anim_dir / name
        if not path.exists():
            continue
        try:
            out[name] = {"manifest_name": a["name"], "tags": a["tags"],
                         "loop_declared": a["loop"],
                         "root_motion_declared": a["root_motion"],
                         **analyze(path)}
        except Exception as e:  # 個別の失敗で全体を止めない
            out[name] = {"error": str(e)}
    json.dump(out, sys.stdout, ensure_ascii=False, indent=1)
    print()


if __name__ == "__main__":
    main()
