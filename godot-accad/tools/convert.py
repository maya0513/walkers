#!/usr/bin/env python3
"""ACCAD の BVH を、体メッシュ付き glTF とクリップ情報へ変換する。

入力は tools/fetch_assets.py が .cache/Female1 へ展開した BVH と
tools/selection.json の選別表。出力は assets/character.glb と
assets/clips.json。

変換内容:
- 単位を cm から m へ、座標を BVH (左が +X、前が +Z) から
  Godot (前が -Z) へ、Y 軸 180 度回転で移す
- 全クリップを in-place 化する。骨盤の水平移動と向きの変化は
  clips.json の root 軌跡へ分離し、制御側が適用する
- 体は ACCAD の 22 骨に一致するカプセル型マネキンを手続き生成する。
  リターゲットは行わない
"""
import hashlib
import json
import math
import pathlib
import struct
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
CACHE = ROOT / ".cache" / "Female1"
ASSETS = ROOT / "assets"


# ---------- 小さい線形代数 ----------
def q_mul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (
        aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw,
        aw * bw - ax * bx - ay * by - az * bz,
    )


def q_axis(axis, deg):
    half = math.radians(deg) / 2.0
    s = math.sin(half)
    return (axis[0] * s, axis[1] * s, axis[2] * s, math.cos(half))


def q_conj(q):
    return (-q[0], -q[1], -q[2], q[3])


def q_norm(q):
    n = math.sqrt(sum(v * v for v in q)) or 1.0
    return tuple(v / n for v in q)


def q_rotate(q, v):
    x, y, z, w = q
    # v + 2 * cross(q.xyz, cross(q.xyz, v) + w * v)
    cx = y * v[2] - z * v[1] + w * v[0]
    cy = z * v[0] - x * v[2] + w * v[1]
    cz = x * v[1] - y * v[0] + w * v[2]
    return (
        v[0] + 2.0 * (y * cz - z * cy),
        v[1] + 2.0 * (z * cx - x * cz),
        v[2] + 2.0 * (x * cy - y * cx),
    )


# BVH から Godot への座標変換は Y 軸 180 度回転
R180 = (0.0, 1.0, 0.0, 0.0)


def map_point(p):
    return (-p[0], p[1], -p[2])


def map_quat(q):
    return q_norm(q_mul(R180, q_mul(q, q_conj(R180))))


# ---------- BVH ----------
class Joint:
    def __init__(self, name, offset, channels, parent):
        self.name = name
        self.offset = offset  # cm, BVH 座標
        self.channels = channels
        self.parent = parent
        self.children = []
        self.channel_index = 0


def parse_bvh(path):
    tokens = []
    motion_lines = []
    in_motion = False
    for line in path.read_text().splitlines():
        if line.strip() == "MOTION":
            in_motion = True
            continue
        if in_motion:
            motion_lines.append(line)
        else:
            tokens.extend(line.split())
    joints = []
    pos = 0

    def parse_joint(parent):
        nonlocal pos
        kind = tokens[pos]
        name = tokens[pos + 1]
        pos += 2
        assert tokens[pos] == "{"
        pos += 1
        offset = None
        channels = []
        joint = Joint(name, None, channels, parent)
        joints.append(joint)
        if parent is not None:
            parent.children.append(joint)
        while tokens[pos] != "}":
            if tokens[pos] == "OFFSET":
                offset = tuple(float(tokens[pos + i]) for i in (1, 2, 3))
                pos += 4
            elif tokens[pos] == "CHANNELS":
                count = int(tokens[pos + 1])
                channels = tokens[pos + 2 : pos + 2 + count]
                pos += 2 + count
            elif tokens[pos] in ("JOINT", "ROOT"):
                parse_joint(joint)
            elif tokens[pos] == "End":
                # End Site { OFFSET ... }
                pos += 2
                assert tokens[pos] == "{"
                pos += 1
                assert tokens[pos] == "OFFSET"
                end_offset = tuple(float(tokens[pos + i]) for i in (1, 2, 3))
                pos += 4
                assert tokens[pos] == "}"
                pos += 1
                joint.end_offset = end_offset
            else:
                raise ValueError(f"unexpected token {tokens[pos]}")
        pos += 1
        joint.offset = offset
        joint.channels = channels
        return joint

    assert tokens[0] == "HIERARCHY"
    pos = 1
    root = parse_joint(None)
    index = 0
    for joint in joints:
        joint.channel_index = index
        index += len(joint.channels)
    frames = int(motion_lines[0].split(":")[1])
    frame_time = float(motion_lines[1].split(":")[1])
    data = [
        [float(v) for v in line.split()]
        for line in motion_lines[2 : 2 + frames]
        if line.strip()
    ]
    assert len(data) == frames
    return root, joints, frame_time, data


def joint_rotation(joint, row):
    """BVH の ZXY オイラー角からクォータニオンを作る。"""
    q = (0.0, 0.0, 0.0, 1.0)
    axes = {"Xrotation": (1, 0, 0), "Yrotation": (0, 1, 0), "Zrotation": (0, 0, 1)}
    for i, ch in enumerate(joint.channels):
        if ch in axes:
            q = q_mul(q, q_axis(axes[ch], row[joint.channel_index + i]))
    return q_norm(q)


def heading_of(root_q_bvh):
    """骨盤の向き（BVH 前方 +Z の水平角）。Godot の heading と一致する。"""
    f = q_rotate(root_q_bvh, (0.0, 0.0, 1.0))
    return math.atan2(f[0], f[2])


def unwrap(angle, prev):
    while angle - prev > math.pi:
        angle -= 2.0 * math.pi
    while angle - prev < -math.pi:
        angle += 2.0 * math.pi
    return angle


# ---------- 体メッシュ ----------
class MeshBuilder:
    def __init__(self, joint_index):
        self.joint_index = joint_index
        self.positions = []
        self.colors = []
        self.joints = []
        self.weights = []
        self.indices = []

    def add_vertex(self, p, color, joint_name):
        self.positions.append(p)
        self.colors.append(color)
        self.joints.append((self.joint_index[joint_name], 0, 0, 0))
        self.weights.append((1.0, 0.0, 0.0, 0.0))
        return len(self.positions) - 1

    def add_quad(self, a, b, c, d):
        self.indices.extend([a, b, c, a, c, d])

    def tube(self, a, b, ra, rb, color, joint_name, sides=10):
        axis = tuple(b[i] - a[i] for i in range(3))
        length = math.sqrt(sum(v * v for v in axis)) or 1.0
        axis = tuple(v / length for v in axis)
        helper = (0.0, 1.0, 0.0) if abs(axis[1]) < 0.9 else (1.0, 0.0, 0.0)
        u = (
            axis[1] * helper[2] - axis[2] * helper[1],
            axis[2] * helper[0] - axis[0] * helper[2],
            axis[0] * helper[1] - axis[1] * helper[0],
        )
        un = math.sqrt(sum(v * v for v in u)) or 1.0
        u = tuple(v / un for v in u)
        v = (
            axis[1] * u[2] - axis[2] * u[1],
            axis[2] * u[0] - axis[0] * u[2],
            axis[0] * u[1] - axis[1] * u[0],
        )
        # 両端に丸みを付けた輪の列
        rings = []
        for t, r_scale, back in [
            (-0.55, 0.55, ra),
            (-0.25, 0.9, ra),
            (0.0, 1.0, 0.0),
            (0.5, 1.0, 0.0),
            (1.0, 1.0, 0.0),
            (1.25, 0.9, rb),
            (1.55, 0.55, rb),
        ]:
            if t < 0:
                center = tuple(a[i] + axis[i] * t * ra for i in range(3))
                radius = ra * r_scale
            elif t > 1:
                center = tuple(b[i] + axis[i] * (t - 1.0) * rb for i in range(3))
                radius = rb * r_scale
            else:
                center = tuple(a[i] + (b[i] - a[i]) * t for i in range(3))
                radius = ra + (rb - ra) * t
            ring = []
            for s in range(sides):
                ang = 2.0 * math.pi * s / sides
                dirv = tuple(
                    u[i] * math.cos(ang) + v[i] * math.sin(ang) for i in range(3)
                )
                p = tuple(center[i] + dirv[i] * radius for i in range(3))
                ring.append(self.add_vertex(p, color, joint_name))
            rings.append(ring)
        for r in range(len(rings) - 1):
            for s in range(sides):
                self.add_quad(
                    rings[r][s],
                    rings[r][(s + 1) % sides],
                    rings[r + 1][(s + 1) % sides],
                    rings[r + 1][s],
                )
        # 端の蓋
        for ring, center_p, flip in [
            (rings[0], tuple(a[i] - axis[i] * ra * 0.85 for i in range(3)), True),
            (rings[-1], tuple(b[i] + axis[i] * rb * 0.85 for i in range(3)), False),
        ]:
            c = self.add_vertex(center_p, color, joint_name)
            for s in range(sides):
                if flip:
                    self.indices.extend([c, ring[(s + 1) % sides], ring[s]])
                else:
                    self.indices.extend([c, ring[s], ring[(s + 1) % sides]])

    def ellipsoid(self, center, radii, color, joint_name, sides=12, rings_n=8):
        rings = []
        for r in range(rings_n + 1):
            phi = math.pi * r / rings_n
            ring = []
            for s in range(sides):
                theta = 2.0 * math.pi * s / sides
                p = (
                    center[0] + radii[0] * math.sin(phi) * math.cos(theta),
                    center[1] + radii[1] * math.cos(phi),
                    center[2] + radii[2] * math.sin(phi) * math.sin(theta),
                )
                ring.append(self.add_vertex(p, color, joint_name))
            rings.append(ring)
        for r in range(rings_n):
            for s in range(sides):
                self.add_quad(
                    rings[r][s],
                    rings[r][(s + 1) % sides],
                    rings[r + 1][(s + 1) % sides],
                    rings[r + 1][s],
                )

    def box(self, center, size, color, joint_name):
        hx, hy, hz = (size[0] / 2, size[1] / 2, size[2] / 2)
        corners = [
            (center[0] + dx, center[1] + dy, center[2] + dz)
            for dx in (-hx, hx)
            for dy in (-hy, hy)
            for dz in (-hz, hz)
        ]
        idx = [self.add_vertex(p, color, joint_name) for p in corners]
        faces = [
            (0, 1, 3, 2),
            (4, 6, 7, 5),
            (0, 4, 5, 1),
            (2, 3, 7, 6),
            (0, 2, 6, 4),
            (1, 5, 7, 3),
        ]
        for f in faces:
            self.add_quad(idx[f[0]], idx[f[1]], idx[f[2]], idx[f[3]])

    def normals(self):
        normals = [[0.0, 0.0, 0.0] for _ in self.positions]
        for i in range(0, len(self.indices), 3):
            a, b, c = (self.positions[self.indices[i + k]] for k in range(3))
            u = tuple(b[k] - a[k] for k in range(3))
            v = tuple(c[k] - a[k] for k in range(3))
            n = (
                u[1] * v[2] - u[2] * v[1],
                u[2] * v[0] - u[0] * v[2],
                u[0] * v[1] - u[1] * v[0],
            )
            for k in range(3):
                idx = self.indices[i + k]
                for axis in range(3):
                    normals[idx][axis] += n[axis]
        out = []
        for n in normals:
            length = math.sqrt(sum(v * v for v in n)) or 1.0
            out.append(tuple(v / length for v in n))
        return out


def rest_positions(joints):
    """回転ゼロの姿勢での関節位置（m、Godot 座標）。骨盤は原点基準。"""
    pos = {}
    for joint in joints:
        off = tuple(v / 100.0 for v in joint.offset)
        if joint.parent is None:
            pos[joint.name] = (0.0, 0.92, 0.0)
        else:
            parent = pos[joint.parent.name]
            mapped = map_point(off)
            pos[joint.name] = tuple(parent[i] + mapped[i] for i in range(3))
    return pos


def build_body(joints, joint_index):
    pos = rest_positions(joints)
    mesh = MeshBuilder(joint_index)
    skin = (0.85, 0.62, 0.48)
    shirt = (0.16, 0.42, 0.48)
    pants = (0.20, 0.22, 0.30)
    shoe = (0.12, 0.12, 0.14)
    hair = (0.16, 0.10, 0.07)
    # 胴体
    mesh.ellipsoid(
        (0.0, pos["Hips"][1] - 0.02, 0.0), (0.155, 0.115, 0.115), pants, "Hips"
    )
    mesh.tube(pos["Hips"], pos["Spine1"], 0.135, 0.145, shirt, "Spine")
    mesh.ellipsoid(
        (0.0, (pos["Spine1"][1] + pos["Neck"][1]) / 2, 0.0),
        (0.165, 0.17, 0.115),
        shirt,
        "Spine1",
    )
    mesh.tube(pos["Neck"], pos["Head"], 0.045, 0.04, skin, "Neck")
    head_center = (0.0, pos["Head"][1] + 0.085, -0.01)
    mesh.ellipsoid(head_center, (0.092, 0.115, 0.10), skin, "Head")
    mesh.ellipsoid(
        (0.0, head_center[1] + 0.035, 0.028), (0.096, 0.10, 0.096), hair, "Head"
    )
    mesh.box((0.0, head_center[1] - 0.01, -0.105), (0.03, 0.04, 0.03), skin, "Head")
    for side in ("Left", "Right"):
        mesh.tube(
            pos[side + "Shoulder"], pos[side + "Arm"], 0.055, 0.05, shirt, side + "Shoulder"
        )
        mesh.tube(
            pos[side + "Arm"], pos[side + "ForeArm"], 0.052, 0.045, shirt, side + "Arm"
        )
        mesh.tube(
            pos[side + "ForeArm"], pos[side + "Hand"], 0.042, 0.034, skin, side + "ForeArm"
        )
        hand = pos[side + "Hand"]
        sign = 1.0 if hand[0] > 0 else -1.0
        mesh.box(
            (hand[0] + sign * 0.045, hand[1], hand[2]),
            (0.09, 0.025, 0.075),
            skin,
            side + "Hand",
        )
        mesh.tube(
            pos[side + "UpLeg"], pos[side + "Leg"], 0.082, 0.06, pants, side + "UpLeg"
        )
        mesh.tube(
            pos[side + "Leg"], pos[side + "Foot"], 0.055, 0.04, pants, side + "Leg"
        )
        foot = pos[side + "Foot"]
        mesh.box(
            (foot[0], 0.028, foot[2] - 0.055), (0.085, 0.055, 0.24), shoe, side + "Foot"
        )
    return mesh, pos


# ---------- glTF ----------
class GlbWriter:
    def __init__(self):
        self.buffer = bytearray()
        self.views = []
        self.accessors = []

    def add_accessor(self, data, comp_type, acc_type, count, minmax=None):
        while len(self.buffer) % 4:
            self.buffer.append(0)
        offset = len(self.buffer)
        self.buffer.extend(data)
        self.views.append(
            {"buffer": 0, "byteOffset": offset, "byteLength": len(data)}
        )
        acc = {
            "bufferView": len(self.views) - 1,
            "componentType": comp_type,
            "count": count,
            "type": acc_type,
        }
        if minmax is not None:
            acc["min"], acc["max"] = minmax
        self.accessors.append(acc)
        return len(self.accessors) - 1

    def floats(self, rows, acc_type):
        flat = [v for row in rows for v in row]
        data = struct.pack("<%df" % len(flat), *flat)
        width = len(rows[0]) if rows else 1
        minmax = None
        if acc_type in ("VEC3", "SCALAR"):
            cols = list(zip(*rows)) if width > 1 else [(r[0],) for r in rows]
            minmax = (
                [min(c) for c in cols],
                [max(c) for c in cols],
            )
        return self.add_accessor(data, 5126, acc_type, len(rows), minmax)

    def write(self, path, gltf):
        gltf["buffers"] = [{"byteLength": len(self.buffer)}]
        gltf["bufferViews"] = self.views
        gltf["accessors"] = self.accessors
        json_bytes = json.dumps(gltf, separators=(",", ":")).encode()
        while len(json_bytes) % 4:
            json_bytes += b" "
        bin_bytes = bytes(self.buffer)
        while len(bin_bytes) % 4:
            bin_bytes += b"\x00"
        total = 12 + 8 + len(json_bytes) + 8 + len(bin_bytes)
        with open(path, "wb") as f:
            f.write(struct.pack("<III", 0x46546C67, 2, total))
            f.write(struct.pack("<II", len(json_bytes), 0x4E4F534A))
            f.write(json_bytes)
            f.write(struct.pack("<II", len(bin_bytes), 0x004E4942))
            f.write(bin_bytes)


def convert_clip(entry, joints, joint_index):
    path = CACHE / entry["file"]
    _, file_joints, frame_time, data = parse_bvh(path)
    assert [j.name for j in file_joints] == [j.name for j in joints], entry["file"]
    start, end = entry["start"], entry["end"]
    rows = data[start:end]
    if entry.get("reverse"):
        rows = list(reversed(rows))
    root = joints[0]
    # 向きと root 軌跡
    headings = []
    prev = None
    for row in rows:
        h = heading_of(joint_rotation(root, row))
        if prev is not None:
            h = unwrap(h, prev)
        headings.append(h)
        prev = h
    h0 = sum(headings[:5]) / min(5, len(headings))
    root0 = (rows[0][0] / 100.0, rows[0][2] / 100.0)
    trajectory = []
    for i, row in enumerate(rows):
        # BVH 水平位置を Godot 座標へ移し、開始時の向きの局所座標にする
        world = (-(row[0] / 100.0 - root0[0]), -(row[2] / 100.0 - root0[1]))
        cos_h, sin_h = math.cos(-h0), math.sin(-h0)
        local = (
            world[0] * cos_h + world[1] * sin_h,
            -world[0] * sin_h + world[1] * cos_h,
        )
        trajectory.append(
            [round(i * frame_time, 4), round(local[0], 4), round(local[1], 4),
             round(headings[i] - h0, 4)]
        )
    if entry.get("reverse"):
        # 逆再生では軌跡も逆向きに組み直す
        base = trajectory[-1]
        trajectory = [
            [round(i * frame_time, 4), round(base[1] - t[1], 4),
             round(base[2] - t[2], 4), round(base[3] - t[3], 4)]
            for i, t in enumerate(reversed(trajectory))
        ]
    # 自然速度（水平移動距離 / 時間）
    dist = 0.0
    for i in range(1, len(rows)):
        dist += math.hypot(
            rows[i][0] - rows[i - 1][0], rows[i][2] - rows[i - 1][2]
        ) / 100.0
    duration = len(rows) * frame_time
    # アニメーションのキー
    times = [i * frame_time for i in range(len(rows))]
    rotations = {j.name: [] for j in joints}
    hips_pos = []
    for i, row in enumerate(rows):
        for joint in joints:
            q = map_quat(joint_rotation(joint, row))
            if joint is root:
                if entry["mode"] == "root":
                    remove = headings[i]
                else:
                    remove = h0
                q = q_norm(q_mul(q_axis((0, 1, 0), -math.degrees(remove)), q))
            rotations[joint.name].append(q)
        hips_pos.append((0.0, row[1] / 100.0, 0.0))
    if entry["mode"] == "loop":
        # ループの継ぎ目に先頭姿勢を置く
        times.append(duration)
        for joint in joints:
            rotations[joint.name].append(rotations[joint.name][0])
        hips_pos.append(hips_pos[0])
    meta = {
        "label": entry["label"],
        "source": entry["file"],
        "frames": [start, end],
        "mode": entry["mode"],
        "duration": round(duration, 4),
        "natural_speed": round(
            (math.hypot(trajectory[-1][1], trajectory[-1][2]) / duration)
            if entry["mode"] == "loop"
            else (dist / duration),
            3,
        )
        if duration
        else 0.0,
        "root_distance": round(dist, 3),
        "root_yaw_deg": round(math.degrees(trajectory[-1][3]), 1),
        "trajectory": trajectory,
    }
    return times, rotations, hips_pos, meta


def main():
    if not CACHE.exists():
        print("error: run tools/fetch_assets.py first", file=sys.stderr)
        return 1
    selection = json.loads((ROOT / "tools" / "selection.json").read_text())
    first = CACHE / selection["clips"][0]["file"]
    root, joints, _, _ = parse_bvh(first)
    joint_index = {j.name: i for i, j in enumerate(joints)}
    mesh, rest_pos = build_body(joints, joint_index)
    writer = GlbWriter()
    # メッシュ
    pos_acc = writer.floats(mesh.positions, "VEC3")
    norm_acc = writer.floats(mesh.normals(), "VEC3")
    color_acc = writer.floats(
        [(c[0], c[1], c[2], 1.0) for c in mesh.colors], "VEC4"
    )
    joints_data = struct.pack(
        "<%dB" % (len(mesh.joints) * 4), *[v for row in mesh.joints for v in row]
    )
    joints_acc = writer.add_accessor(joints_data, 5121, "VEC4", len(mesh.joints))
    weights_acc = writer.floats(mesh.weights, "VEC4")
    index_data = struct.pack("<%dI" % len(mesh.indices), *mesh.indices)
    index_acc = writer.add_accessor(
        index_data, 5125, "SCALAR", len(mesh.indices) // 3 * 3 // 3 * 3
    )
    # 上の count は要素数。三角形数ではないので直す
    writer.accessors[index_acc]["count"] = len(mesh.indices)
    # 逆バインド行列（回転は単位、平行移動は rest 位置の逆）
    ibm = []
    for joint in joints:
        p = rest_pos[joint.name]
        ibm.extend(
            [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, -p[0], -p[1], -p[2], 1]
        )
    ibm_acc = writer.add_accessor(
        struct.pack("<%df" % len(ibm), *ibm), 5126, "MAT4", len(joints)
    )
    # ノード: 0=Character, 1=Mesh, 2..=関節
    nodes = [{"name": "Character", "children": [1, 2]}]
    nodes.append({"name": "Body", "mesh": 0, "skin": 0})
    node_of = {}
    for i, joint in enumerate(joints):
        node_of[joint.name] = 2 + i
    for joint in joints:
        if joint.parent is None:
            translation = [0.0, rest_pos[joint.name][1], 0.0]
        else:
            off = map_point(tuple(v / 100.0 for v in joint.offset))
            translation = list(off)
        node = {"name": joint.name, "translation": translation}
        if joint.children:
            node["children"] = [node_of[c.name] for c in joint.children]
        nodes.append(node)
    # アニメーション
    animations = []
    clips_meta = {}
    for entry in selection["clips"]:
        times, rotations, hips_pos, meta = convert_clip(entry, joints, joint_index)
        clips_meta[entry["name"]] = meta
        time_acc = writer.floats([(t,) for t in times], "SCALAR")
        samplers = []
        channels = []
        for joint in joints:
            rot_acc = writer.floats(rotations[joint.name], "VEC4")
            samplers.append(
                {"input": time_acc, "output": rot_acc, "interpolation": "LINEAR"}
            )
            channels.append(
                {
                    "sampler": len(samplers) - 1,
                    "target": {"node": node_of[joint.name], "path": "rotation"},
                }
            )
        hips_acc = writer.floats(hips_pos, "VEC3")
        samplers.append(
            {"input": time_acc, "output": hips_acc, "interpolation": "LINEAR"}
        )
        channels.append(
            {
                "sampler": len(samplers) - 1,
                "target": {"node": node_of["Hips"], "path": "translation"},
            }
        )
        animations.append(
            {"name": entry["name"], "samplers": samplers, "channels": channels}
        )
        print(
            entry["name"], meta["duration"], "s speed", meta["natural_speed"],
            "yaw", meta["root_yaw_deg"],
        )
    gltf = {
        "asset": {"version": "2.0", "generator": "humanoid-playground godot-accad convert.py"},
        "scene": 0,
        "scenes": [{"nodes": [0]}],
        "nodes": nodes,
        "meshes": [
            {
                "name": "Body",
                "primitives": [
                    {
                        "attributes": {
                            "POSITION": pos_acc,
                            "NORMAL": norm_acc,
                            "COLOR_0": color_acc,
                            "JOINTS_0": joints_acc,
                            "WEIGHTS_0": weights_acc,
                        },
                        "indices": index_acc,
                        "material": 0,
                    }
                ],
            }
        ],
        "materials": [
            {
                "name": "Body",
                "pbrMetallicRoughness": {
                    "baseColorFactor": [1, 1, 1, 1],
                    "metallicFactor": 0.0,
                    "roughnessFactor": 0.85,
                },
            }
        ],
        "skins": [
            {
                "name": "Skeleton",
                "joints": [node_of[j.name] for j in joints],
                "inverseBindMatrices": ibm_acc,
                "skeleton": node_of["Hips"],
            }
        ],
        "animations": animations,
    }
    ASSETS.mkdir(exist_ok=True)
    glb_path = ASSETS / "character.glb"
    writer.write(glb_path, gltf)
    meta_doc = {
        "subject": selection["subject"],
        "source_zip": selection["source_zip"],
        "bones": [j.name for j in joints],
        "clips": clips_meta,
    }
    (ASSETS / "clips.json").write_text(
        json.dumps(meta_doc, ensure_ascii=False, indent=1) + "\n"
    )
    print("wrote", glb_path, glb_path.stat().st_size, "bytes")
    print(
        "glb sha256",
        hashlib.sha256(glb_path.read_bytes()).hexdigest(),
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
