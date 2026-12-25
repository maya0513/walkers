extends Node
## CMU Subject 83 trial 32（階段上り3段）の再生デモ。
## BVHは .cache/cmu/ から読み、FKでカプセル型マネキンを駆動する。
## 素材は同梱しない。取得は tools/fetch_assets.py。

const SCALE := 0.056444
const BVH_PATH := "res://.cache/cmu/83_32.bvh"
const RISER := 0.166
const TREAD := 0.30

var joints: Array = []  # {name,parent,offset,channels,chan_idx}
var frames: Array = []
var frame_time := 1.0 / 120.0
var world: Node3D
var camera: Camera3D
var segments: Array = []  # {node,parent,name}
var spheres: Array = []
var tick := 0
var mode := "demo"
var camera_mode := "diag"
var capture_dir := ""
var capture_stride := 2
var capture_count := 0
var sub_viewport: SubViewport
var finished := false


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--replay":
			mode = "replay"
		elif arg == "--preview":
			mode = "preview"
		elif arg.begins_with("--camera="):
			camera_mode = arg.trim_prefix("--camera=")
		elif arg.begins_with("--capture="):
			capture_dir = arg.trim_prefix("--capture=")
		elif arg.begins_with("--capture-stride="):
			capture_stride = maxi(1, int(arg.trim_prefix("--capture-stride=")))
	if not _load_bvh():
		push_error("BVHがありません。tools/fetch_assets.py を実行してください: " + BVH_PATH)
		get_tree().quit(1)
		return
	world = Node3D.new()
	if capture_dir != "":
		sub_viewport = SubViewport.new()
		sub_viewport.size = Vector2i(1280, 720)
		sub_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(sub_viewport)
		sub_viewport.add_child(world)
	else:
		add_child(world)
	_build_scene()
	_update_pose(0)


func _load_bvh() -> bool:
	var path := ProjectSettings.globalize_path(BVH_PATH)
	if not FileAccess.file_exists(path):
		return false
	var text := FileAccess.get_file_as_string(path)
	var toks := text.replace("{", " { ").replace("}", " } ").split(" ", false)
	# 改行・タブも区切る
	var clean: Array = []
	for t in toks:
		for u in t.split("\n", false):
			for v in u.split("\t", false):
				for w in v.split("\r", false):
					clean.append(w)
	toks = clean
	var i := 0
	var stack: Array = []
	while i < toks.size():
		var t: String = toks[i]
		i += 1
		if t == "ROOT" or t == "JOINT":
			var j := {"name": toks[i], "parent": stack[-1] if stack.size() > 0 else -1,
				"offset": Vector3.ZERO, "channels": [], "chan_idx": []}
			i += 2  # name and {
			joints.append(j)
			stack.append(joints.size() - 1)
		elif t == "End":
			var j := {"name": joints[stack[-1]]["name"] + "End", "parent": stack[-1],
				"offset": Vector3.ZERO, "channels": [], "chan_idx": []}
			i += 2  # Site and {
			joints.append(j)
			stack.append(joints.size() - 1)
		elif t == "OFFSET":
			joints[stack[-1]]["offset"] = Vector3(float(toks[i]), float(toks[i + 1]), float(toks[i + 2]))
			i += 3
		elif t == "CHANNELS":
			var n := int(toks[i])
			i += 1
			var ch: Array = []
			for k in n:
				ch.append(toks[i + k])
			i += n
			joints[stack[-1]]["channels"] = ch
		elif t == "}":
			stack.pop_back()
		elif t == "MOTION":
			break
	var idx := 0
	for j in joints:
		var ci: Array = []
		for k in j["channels"].size():
			ci.append(idx + k)
		j["chan_idx"] = ci
		idx += j["channels"].size()
	# Frames: N / Frame Time: x
	while i < toks.size() and toks[i] != "Frames:":
		i += 1
	var nf := int(toks[i + 1])
	frame_time = float(toks[i + 4])
	i += 5
	for f in nf:
		var frame: Array = []
		for k in idx:
			frame.append(float(toks[i + f * idx + k]))
		frames.append(frame)
	frames.pop_front()  # 先頭のTポーズ
	return frames.size() > 0


func _fk(frame: Array) -> Dictionary:
	var pos := {}
	var mats := {}
	for ji in joints.size():
		var j: Dictionary = joints[ji]
		var parent: int = j["parent"]
		var ppos := Vector3.ZERO
		var pmat := Basis.IDENTITY
		if parent >= 0:
			ppos = pos[joints[parent]["name"]]
			pmat = mats[joints[parent]["name"]]
		var p: Vector3 = ppos + pmat * j["offset"]
		var vals := {}
		for k in j["channels"].size():
			vals[j["channels"][k]] = frame[j["chan_idx"][k]]
		if vals.has("Xposition"):
			p = Vector3(vals["Xposition"], vals["Yposition"], vals["Zposition"])
		var m := pmat
		for ch in j["channels"]:
			if ch.ends_with("rotation"):
				var axis := Vector3.RIGHT
				if ch.begins_with("Y"):
					axis = Vector3.UP
				elif ch.begins_with("Z"):
					axis = Vector3.BACK
				m = m * Basis(axis, deg_to_rad(vals[ch]))
		pos[j["name"]] = p
		mats[j["name"]] = m
	var out := {}
	for name in pos:
		var p: Vector3 = pos[name] * SCALE
		out[name] = Vector3(p.x - 0.52, p.y - 0.075, p.z - 1.80)
	return out


func _material(color: Color, roughness := 0.85) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mat.metallic_specular = 0.2
	return mat


func _box(center: Vector3, size: Vector3, color: Color) -> void:
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = _material(color, 1.0)
	mi.mesh = mesh
	mi.position = center
	world.add_child(mi)


func _build_scene() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.13, 0.15, 0.18)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.58, 0.62)
	e.ambient_light_energy = 0.35
	env.environment = e
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_energy = 0.85
	sun.shadow_enabled = true
	world.add_child(sun)
	# 床と一様な階段（蹴上げ0.166m、踏面0.30m、3段＋踊り場）
	_box(Vector3(0, -0.05, -0.65), Vector3(3.0, 0.1, 7.7), Color(0.38, 0.40, 0.42))
	for s in 3:
		var top := RISER * float(s + 1)
		var z_front := -1.81 - TREAD * float(s)
		var depth := TREAD if s < 2 else 1.8
		_box(Vector3(0, top / 2.0, z_front - depth / 2.0),
			Vector3(1.6, top, depth), Color(0.62, 0.60, 0.55))
	# カプセル型マネキン（骨ごとの円柱と関節球）
	var cyl := CylinderMesh.new()
	cyl.top_radius = 1.0
	cyl.bottom_radius = 1.0
	cyl.height = 1.0
	cyl.radial_segments = 12
	cyl.material = _material(Color(0.35, 0.55, 0.85))
	var sph := SphereMesh.new()
	sph.radius = 1.0
	sph.height = 2.0
	sph.radial_segments = 16
	sph.rings = 8
	sph.material = _material(Color(0.28, 0.45, 0.72))
	for j in joints:
		if j["parent"] < 0:
			continue
		var parent_name: String = joints[j["parent"]]["name"]
		if parent_name.contains("Finger") or parent_name.contains("Thumb"):
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = cyl
		world.add_child(mi)
		segments.append({"node": mi, "parent": parent_name, "name": j["name"]})
		var sp := MeshInstance3D.new()
		sp.mesh = sph
		world.add_child(sp)
		spheres.append({"node": sp, "name": j["name"]})
	camera = Camera3D.new()
	camera.fov = 50.0
	world.add_child(camera)
	camera.current = true


func _update_pose(frame_idx: int) -> void:
	var pos := _fk(frames[clampi(frame_idx, 0, frames.size() - 1)])
	for seg in segments:
		var a: Vector3 = pos[seg["parent"]]
		var b: Vector3 = pos[seg["name"]]
		var d := b - a
		var len := d.length()
		var node: MeshInstance3D = seg["node"]
		if len < 0.001:
			node.visible = false
			continue
		node.visible = true
		node.position = (a + b) / 2.0
		var dir := d / len
		var basis := Basis()
		var y := dir
		var x := Vector3.UP.cross(y)
		if x.length() < 0.001:
			x = Vector3.RIGHT
		x = x.normalized()
		var z := x.cross(y).normalized()
		basis = Basis(x, y, z)
		node.basis = basis.scaled(Vector3(0.055, len, 0.055))
	for sp in spheres:
		var node: MeshInstance3D = sp["node"]
		node.position = pos[sp["name"]]
		var r := 0.12 if sp["name"] == "Head" else 0.06
		node.scale = Vector3.ONE * r
	var target: Vector3 = pos["Hips"] + Vector3(0, 0.25, 0)
	var offset := Vector3(2.2, 0.73, 2.2)
	if camera_mode == "front":
		offset = Vector3(0, 0.3, -3.1)
	elif camera_mode == "side":
		offset = Vector3(3.1, 0.3, 0)
	camera.position = target + offset
	camera.look_at(target, Vector3.UP)


func _physics_process(_delta: float) -> void:
	if finished:
		return
	var frame_idx := tick * 2
	if frame_idx >= frames.size():
		finished = true
		if mode == "replay":
			var first: Vector3 = _fk(frames[0])["Hips"]
			var last: Vector3 = _fk(frames[-1])["Hips"]
			var summary := {
				"implementation": "godot-cmu-stairs",
				"clip": "83_32",
				"frames": frames.size(),
				"duration_s": snappedf(frames.size() * frame_time, 0.001),
				"hips_delta_m": [snappedf(last.x - first.x, 0.001),
					snappedf(last.y - first.y, 0.001), snappedf(last.z - first.z, 0.001)],
				"riser_m": RISER, "tread_m": TREAD, "steps": 3,
				"loopable": false,
			}
			print("EVAL_SUMMARY " + JSON.stringify(summary))
		get_tree().quit()
		return
	_update_pose(frame_idx)
	if capture_dir != "" and tick % capture_stride == 0:
		RenderingServer.force_draw(false)
		var img := sub_viewport.get_texture().get_image()
		img.save_png(capture_dir.path_join("frame%08d.png" % capture_count))
		capture_count += 1
	tick += 1
