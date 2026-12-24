#!/usr/bin/env python3
"""ACCAD Female1のBVHをモーションマッチング用データベースへ変換する。

BVH座標（左が+X、上+Y、前+Z、cm）をGodot座標（右+X、上+Y、後+Z、m）へ
Y軸180度回転で移す。各クリップは仮想root（Hips XZと向きを平滑化した
地面上の点）の初期位置・初期向きを原点・-Z向きへ正規化する。
左右反転版も生成し、転換イベントの左右不足を補う。

出力:
  assets/database.bin   float32 little-endian、フレームごとの固定長レコード
  assets/database.json  骨格、クリップ表、レコード配置、統計
"""

from __future__ import annotations

import hashlib
import json
import math
import pathlib
import re
import struct
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]
CACHE = ROOT / ".cache" / "Female1_bvh"
ASSETS = ROOT / "assets"
SELECTION = ROOT / "tools" / "selection.json"

# レコード配置（float数）
# hips_rel(3) quats(22*4) root_pos(2) root_yaw(1) root_vel(2) ang_vel(1)
# foot_l_rel(3) foot_r_rel(3) foot_l_vel(3) foot_r_vel(3)
FRAME_STRIDE = 3 + 88 + 2 + 1 + 2 + 1 + 3 + 3 + 3 + 3
ROOT_SMOOTH_WINDOW = 7  # 30fpsで約0.23秒


def q_axis(axis: tuple[float, float, float], degrees: float) -> tuple[float, float, float, float]:
    half = math.radians(degrees) * 0.5
    s = math.sin(half)
    return (axis[0] * s, axis[1] * s, axis[2] * s, math.cos(half))


def q_mul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (
        aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw,
        aw * bw - ax * bx - ay * by - az * bz,
    )


def q_conj(q):
    return (-q[0], -q[1], -q[2], q[3])


def q_norm(q):
    length = math.sqrt(sum(v * v for v in q)) or 1.0
    return tuple(v / length for v in q)


def q_rotate(q, v):
    qv = (v[0], v[1], v[2], 0.0)
    r = q_mul(q_mul(q, qv), q_conj(q))
    return (r[0], r[1], r[2])


def bvh_euler_to_quat(z_deg: float, x_deg: float, y_deg: float):
    # CHANNELS順 Zrotation Xrotation Yrotation。R = Rz * Rx * Ry。
    q = q_mul(q_axis((0, 0, 1), z_deg), q_mul(q_axis((1, 0, 0), x_deg), q_axis((0, 1, 0), y_deg)))
    # Godot座標への変換（Y軸180度回転による共役）: 軸 (x,y,z)->(-x,y,-z)
    return q_norm((-q[0], q[1], -q[2], q[3]))


def to_godot_vec(v):
    return (-v[0] / 100.0, v[1] / 100.0, -v[2] / 100.0)


class Joint:
    def __init__(self, name, parent):
        self.name = name
        self.parent = parent
        self.offset = (0.0, 0.0, 0.0)
        self.end_offset = None
        self.channels: list[str] = []
        self.channel_start = 0
        self.children: list[Joint] = []


def parse_bvh(path: pathlib.Path):
    tokens = re.findall(r"\{|\}|[^\s{}]+", path.read_text(encoding="utf-8", errors="replace"))
    pos = 0
    joints: list[Joint] = []

    def peek():
        return tokens[pos] if pos < len(tokens) else ""

    def take():
        nonlocal pos
        token = tokens[pos]
        pos += 1
        return token

    def parse_joint(parent):
        kind = take()  # ROOT or JOINT
        name = take()
        joint = Joint(name, parent)
        joints.append(joint)
        if parent is not None:
            parent.children.append(joint)
        assert take() == "{"
        while peek() != "}":
            token = take()
            if token == "OFFSET":
                joint.offset = to_godot_vec(tuple(float(take()) for _ in range(3)))
            elif token == "CHANNELS":
                count = int(take())
                joint.channels = [take() for _ in range(count)]
            elif token in ("JOINT", "ROOT"):
                pos_backup = pos
                # parse_joint expects to read kind itself; rewind one token
                globals_pos = pos_backup - 1
                # emulate rewind via closure variable
                nonlocal_pos_set(globals_pos)
                parse_joint(joint)
            elif token == "End":
                assert take() == "Site"
                assert take() == "{"
                assert take() == "OFFSET"
                joint.end_offset = to_godot_vec(tuple(float(take()) for _ in range(3)))
                assert take() == "}"
            else:
                raise ValueError(f"unexpected token {token} in {path}")
        assert take() == "}"
        return joint

    def nonlocal_pos_set(value):
        nonlocal pos
        pos = value

    assert take() == "HIERARCHY"
    root = parse_joint(None)
    assert take() == "MOTION"
    assert take() == "Frames:"
    frame_count = int(take())
    assert take() == "Frame"
    assert take() == "Time:"
    frame_time = float(take())
    channel_count = 0
    for joint in joints:
        joint.channel_start = channel_count
        channel_count += len(joint.channels)
    values = [float(t) for t in tokens[pos:]]
    expected = frame_count * channel_count
    if len(values) < expected:
        raise ValueError(f"{path}: motion values {len(values)} < {expected}")
    frames = [values[i * channel_count:(i + 1) * channel_count] for i in range(frame_count)]
    return root, joints, frames, frame_time


def smooth(values: list[float], window: int) -> list[float]:
    if window <= 1 or len(values) < 3:
        return list(values)
    half = window // 2
    out = []
    prefix = [0.0]
    for v in values:
        prefix.append(prefix[-1] + v)
    for i in range(len(values)):
        lo = max(0, i - half)
        hi = min(len(values), i + half + 1)
        out.append((prefix[hi] - prefix[lo]) / (hi - lo))
    return out


def unwrap(angles: list[float]) -> list[float]:
    out = []
    offset = 0.0
    prev = None
    for angle in angles:
        if prev is not None:
            diff = angle - prev
            if diff > math.pi:
                offset -= 2 * math.pi
            elif diff < -math.pi:
                offset += 2 * math.pi
        out.append(angle + offset)
        prev = angle
    return out


def derivative(values, dt):
    n = len(values)
    out = []
    for i in range(n):
        lo = max(0, i - 1)
        hi = min(n - 1, i + 1)
        span = (hi - lo) * dt or dt
        if isinstance(values[i], tuple):
            out.append(tuple((values[hi][k] - values[lo][k]) / span for k in range(len(values[i]))))
        else:
            out.append((values[hi] - values[lo]) / span)
    return out


def convert_clip(path: pathlib.Path):
    root, joints, frames, frame_time = parse_bvh(path)
    dt = frame_time
    hips_world = []
    local_quats = []  # per frame list per joint
    for frame in frames:
        hips_world.append(to_godot_vec(tuple(frame[root.channel_start:root.channel_start + 3])))
        quats = []
        for joint in joints:
            start = joint.channel_start
            if joint is root:
                z, x, y = frame[start + 3:start + 6]
            else:
                z, x, y = frame[start:start + 3]
            quats.append(bvh_euler_to_quat(z, x, y))
        # クォータニオン符号の連続化
        if local_quats:
            prev = local_quats[-1]
            quats = [
                q if sum(a * b for a, b in zip(q, p)) >= 0 else tuple(-v for v in q)
                for q, p in zip(quats, prev)
            ]
        local_quats.append(quats)

    # 仮想root: Hips XZ平滑化、向きはHips前方ベクトルのyaw平滑化
    root_x = smooth([p[0] for p in hips_world], ROOT_SMOOTH_WINDOW)
    root_z = smooth([p[2] for p in hips_world], ROOT_SMOOTH_WINDOW)
    yaws = []
    for quats in local_quats:
        forward = q_rotate(quats[0], (0.0, 0.0, -1.0))
        yaws.append(math.atan2(-forward[0], -forward[2]))
    root_yaw = smooth(unwrap(yaws), ROOT_SMOOTH_WINDOW)

    # 初期rootを原点・yaw 0へ正規化
    origin_x, origin_z, origin_yaw = root_x[0], root_z[0], root_yaw[0]
    cos_o, sin_o = math.cos(-origin_yaw), math.sin(-origin_yaw)

    def normalize_point(x, z):
        dx, dz = x - origin_x, z - origin_z
        # Y軸 -origin_yaw 回転: x' = cos*x + sin*z ; z' = -sin*x + cos*z
        return (cos_o * dx + sin_o * dz, -sin_o * dx + cos_o * dz)

    records = []
    foot_rel = {"LeftFoot": [], "RightFoot": []}
    joint_index = {j.name: i for i, j in enumerate(joints)}
    for i, frame in enumerate(frames):
        yaw = root_yaw[i] - origin_yaw
        rx, rz = normalize_point(root_x[i], root_z[i])
        # Hips位置をroot相対・root向き基準へ
        hx, hz = normalize_point(hips_world[i][0], hips_world[i][2])
        dx, dz = hx - rx, hz - rz
        cos_y, sin_y = math.cos(-yaw), math.sin(-yaw)
        hips_rel = (cos_y * dx + sin_y * dz, hips_world[i][1], -sin_y * dx + cos_y * dz)
        # Hips回転をroot向き相対へ
        q_yaw_inv = q_axis((0, 1, 0), -math.degrees(root_yaw[i]))
        quats = list(local_quats[i])
        quats[0] = q_norm(q_mul(q_yaw_inv, quats[0]))
        # FK（root相対・root向き基準）で足位置を求める
        global_pos = [None] * len(joints)
        global_quat = [None] * len(joints)
        for j, joint in enumerate(joints):
            if joint.parent is None:
                global_pos[j] = hips_rel
                global_quat[j] = quats[j]
            else:
                p = joint_index[joint.parent.name]
                rotated = q_rotate(global_quat[p], joint.offset)
                global_pos[j] = tuple(global_pos[p][k] + rotated[k] for k in range(3))
                global_quat[j] = q_norm(q_mul(global_quat[p], quats[j]))
        for name in foot_rel:
            foot_rel[name].append(global_pos[joint_index[name]])
        records.append({
            "hips_rel": hips_rel,
            "quats": quats,
            "root_pos": (rx, rz),
            "root_yaw": yaw,
        })

    root_vel_world = derivative([r["root_pos"] for r in records], dt)
    ang_vel = derivative([r["root_yaw"] for r in records], dt)
    foot_vel = {name: derivative(vals, dt) for name, vals in foot_rel.items()}
    for i, record in enumerate(records):
        yaw = record["root_yaw"]
        cos_y, sin_y = math.cos(-yaw), math.sin(-yaw)
        vx, vz = root_vel_world[i]
        record["root_vel"] = (cos_y * vx + sin_y * vz, -sin_y * vx + cos_y * vz)
        record["ang_vel"] = ang_vel[i]
        record["foot_l"] = foot_rel["LeftFoot"][i]
        record["foot_r"] = foot_rel["RightFoot"][i]
        record["foot_l_vel"] = foot_vel["LeftFoot"][i]
        record["foot_r_vel"] = foot_vel["RightFoot"][i]
    return joints, records, dt


MIRROR_PAIRS = [
    ("LeftShoulder", "RightShoulder"),
    ("LeftArm", "RightArm"),
    ("LeftForeArm", "RightForeArm"),
    ("LeftHand", "RightHand"),
    ("LeftUpLeg", "RightUpLeg"),
    ("LeftLeg", "RightLeg"),
    ("LeftFoot", "RightFoot"),
    ("LeftToeBase", "RightToeBase"),
]


def mirror_records(records, joints):
    index = {j.name: i for i, j in enumerate(joints)}
    swap = list(range(len(joints)))
    for left, right in MIRROR_PAIRS:
        swap[index[left]], swap[index[right]] = index[right], index[left]

    def mirror_quat(q):
        # X反転の共役: 軸 (x,y,z) -> (x,-y,-z)
        return (q[0], -q[1], -q[2], q[3])

    out = []
    for record in records:
        quats = [mirror_quat(record["quats"][swap[j]]) for j in range(len(joints))]
        out.append({
            "hips_rel": (-record["hips_rel"][0], record["hips_rel"][1], record["hips_rel"][2]),
            "quats": quats,
            "root_pos": (-record["root_pos"][0], record["root_pos"][1]),
            "root_yaw": -record["root_yaw"],
            "root_vel": (-record["root_vel"][0], record["root_vel"][1]),
            "ang_vel": -record["ang_vel"],
            "foot_l": (-record["foot_r"][0], record["foot_r"][1], record["foot_r"][2]),
            "foot_r": (-record["foot_l"][0], record["foot_l"][1], record["foot_l"][2]),
            "foot_l_vel": (-record["foot_r_vel"][0], record["foot_r_vel"][1], record["foot_r_vel"][2]),
            "foot_r_vel": (-record["foot_l_vel"][0], record["foot_l_vel"][1], record["foot_l_vel"][2]),
        })
    return out


def flatten(record) -> list[float]:
    values = list(record["hips_rel"])
    for q in record["quats"]:
        values.extend(q)
    values.extend(record["root_pos"])
    values.append(record["root_yaw"])
    values.extend(record["root_vel"])
    values.append(record["ang_vel"])
    values.extend(record["foot_l"])
    values.extend(record["foot_r"])
    values.extend(record["foot_l_vel"])
    values.extend(record["foot_r_vel"])
    assert len(values) == FRAME_STRIDE, len(values)
    return values


def main() -> int:
    selection = json.loads(SELECTION.read_text(encoding="utf-8"))
    if not CACHE.exists():
        print("BVH cache not found. Run tools/fetch_assets.py first.", file=sys.stderr)
        return 1
    ASSETS.mkdir(parents=True, exist_ok=True)
    all_values: list[float] = []
    clips_meta = []
    bones_meta = None
    frame_cursor = 0
    total_seconds = 0.0
    for entry in selection["clips"]:
        path = CACHE / entry["file"]
        joints, records, dt = convert_clip(path)
        if bones_meta is None:
            index = {j.name: i for i, j in enumerate(joints)}
            bones_meta = [
                {
                    "name": j.name,
                    "parent": index[j.parent.name] if j.parent else -1,
                    "offset": list(j.offset),
                    "end_offset": list(j.end_offset) if j.end_offset else None,
                }
                for j in joints
            ]
        variants = [(entry["name"], False, records)]
        if selection.get("mirror"):
            variants.append((entry["name"] + "_mirror", True, mirror_records(records, joints)))
        for name, mirrored, recs in variants:
            speeds = [math.hypot(r["root_vel"][0], r["root_vel"][1]) for r in recs]
            speeds_sorted = sorted(speeds)
            median_speed = speeds_sorted[len(speeds_sorted) // 2]
            clips_meta.append({
                "name": name,
                "source": entry["file"],
                "category": entry["category"],
                "mirrored": mirrored,
                "start_frame": frame_cursor,
                "frame_count": len(recs),
                "duration": len(recs) * dt,
                "yaw_delta_deg": math.degrees(recs[-1]["root_yaw"] - recs[0]["root_yaw"]),
                "median_root_speed": median_speed,
                "displacement": [
                    recs[-1]["root_pos"][0] - recs[0]["root_pos"][0],
                    recs[-1]["root_pos"][1] - recs[0]["root_pos"][1],
                ],
            })
            for record in recs:
                all_values.extend(flatten(record))
            frame_cursor += len(recs)
            total_seconds += len(recs) * dt
    binary = struct.pack(f"<{len(all_values)}f", *all_values)
    (ASSETS / "database.bin").write_bytes(binary)
    metadata = {
        "format_version": 1,
        "frame_rate": 30,
        "frame_stride": FRAME_STRIDE,
        "total_frames": frame_cursor,
        "total_seconds": total_seconds,
        "root_smooth_window_frames": ROOT_SMOOTH_WINDOW,
        "bones": bones_meta,
        "clips": clips_meta,
        "database_sha256": hashlib.sha256(binary).hexdigest(),
        "source_archive": selection["source_archive"],
        "source_sha256": selection["source_sha256"],
    }
    (ASSETS / "database.json").write_text(
        json.dumps(metadata, ensure_ascii=False, indent=1) + "\n", encoding="utf-8"
    )
    print(f"clips={len(clips_meta)} frames={frame_cursor} seconds={total_seconds:.1f}")
    print(f"database.bin bytes={len(binary)} sha256={metadata['database_sha256']}")
    for clip in clips_meta:
        if not clip["mirrored"]:
            print(
                f"{clip['name']:36s} frames={clip['frame_count']:4d} "
                f"dur={clip['duration']:5.2f}s yaw={clip['yaw_delta_deg']:7.1f} "
                f"median_speed={clip['median_root_speed']:.2f}"
            )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
