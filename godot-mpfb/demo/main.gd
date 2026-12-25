extends Node3D
## 評価コース兼デモ。手動操作、入力再生（--replay）、
## 代表カット撮影（--preview --camera=front|side|diag --capture=<dir>）、
## ギャラリー撮影（--gallery --capture=<dir>）、
## 髪の揺れ物シナリオ（--spring [--spring=off] [--capture=<dir>]）。
## 撮影はSubViewportを強制描画してフレーム保存するため、画面の提示に依存しない。

const CharacterScene := preload("res://character/character.tscn")
const GALLERY := ["Sit_Ground_Idle", "Sleeping", "Pick Up", "Open Door",
		"Rope Pull", "Throw Object", "Clapping", "Greeting", "Head Nod",
		"Idle Listening", "Kneel", "Crawl", "Swim_2", "Climb Ladder",
		"Climb Wall", "Kick Front", "Dance_Arm_Pump", "Death_B",
		"Zombie_Rise", "Hammering", "Chop_Wood", "Guitar_Playing",
		"Meditate", "Pushup", "Sitting Writing", "Walk_Female"]

var character: CharacterBody3D
var camera: Camera3D
var mode := "manual"
var body_id := "female_adult"
var rest_fix_mode := "twist"
var spring_on := true
var spring_stiffness := 1.0
var spring_drag := -1.0
var cam_yaw := 0.0
var gallery_idx := 0

# 入力再生
var segments: Array = []
var seg_idx := 0
var seg_time := 0.0
var replay_bodies: Array = []
var results := {}
var metrics := {}
var frame := 0
var preview_cam := "side"
var capture_dir := ""
var capture_stride := 1
var viewport: SubViewport
var world_root: Node3D
var gallery_label: Label
var gallery_chair: Node3D


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a == "--replay":
			mode = "replay"
		elif a == "--replay-all":
			mode = "replay_all"
		elif a == "--preview":
			mode = "preview"
		elif a == "--gallery":
			mode = "gallery"
		elif a == "--pose-probe":
			mode = "pose_probe"
		elif a == "--spring":
			mode = "spring"
		elif a.begins_with("--spring="):
			spring_on = a.trim_prefix("--spring=") != "off"
		elif a.begins_with("--spring-stiffness="):
			spring_stiffness = float(a.trim_prefix("--spring-stiffness="))
		elif a.begins_with("--spring-drag="):
			spring_drag = float(a.trim_prefix("--spring-drag="))
		elif a.begins_with("--camera="):
			preview_cam = a.trim_prefix("--camera=")
		elif a.begins_with("--capture="):
			capture_dir = a.trim_prefix("--capture=")
		elif a.begins_with("--capture-stride="):
			capture_stride = maxi(1, int(a.trim_prefix("--capture-stride=")))
		elif a.begins_with("--body="):
			body_id = a.trim_prefix("--body=")
		elif a.begins_with("--rest-fix="):
			rest_fix_mode = a.trim_prefix("--rest-fix=")
	if mode == "pose_probe":
		_run_pose_probe()
	elif mode in ["preview", "gallery"] or (mode == "spring"
			and capture_dir != ""):
		_setup_capture()
	else:
		_build_course(self)
		character = CharacterScene.instantiate()
		character.body_id = body_id
		character.rest_fix_mode = rest_fix_mode
		_apply_spring_setting()
		add_child(character)
		if mode == "spring":
			_start_spring_scenario()
		_reset_character()
		camera = Camera3D.new()
		add_child(camera)
		if mode in ["replay", "replay_all"]:
			replay_bodies = [body_id] if mode == "replay" else \
					["male_adult", "female_adult", "male_muscular",
					"female_heavy", "female_elderly", "male_slim"]
			_start_body_replay(replay_bodies[0])


func _reset_character() -> void:
	character.global_position = Vector3(0, 0.05, 0)
	character.rotation = Vector3.ZERO
	character.velocity = Vector3.ZERO
	character.input_direction = Vector3.ZERO
	character.target_speed = 0.0
	character.facing_fixed = false
	character.crouching = false
	character.stop_gallery()


# --- コース構築 -------------------------------------------------------------

func _box(parent: Node3D, pos: Vector3, size: Vector3, color: Color,
		rot_z := 0.0, collide := true) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	box.material = mat
	mesh.mesh = box
	if not collide:
		mesh.position = pos
		mesh.rotation.z = rot_z
		parent.add_child(mesh)
		return mesh
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation.z = rot_z
	body.add_child(mesh)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	parent.add_child(body)
	return mesh


# 撮影時は小道具としゃがみ通路のバーを写さない（支柱のないバーが
# 遠景で浮遊する線状マーカーに見えるため）。衝突形状は残す。
func _build_course(parent: Node3D, hide_props := false) -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.75, 0.8, 0.85)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.65, 0.65, 0.65)
	env.environment = e
	parent.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	parent.add_child(sun)
	# 地面（直線レーン＋転換広場）。接地が読めるよう2m間隔の目印を引く
	_box(parent, Vector3(2, -0.05, -12), Vector3(28, 0.1, 56), Color(0.55, 0.6, 0.55))
	for i in range(-12, 3):
		_box(parent, Vector3(0, 0.005, i * 2.0), Vector3(2.4, 0.01, 0.12),
				Color(0.9, 0.9, 0.9), 0.0, false)
	for i in range(-1, 7):
		_box(parent, Vector3(i * 2.0, 0.005, SLOPE_LANE_Z), Vector3(0.12, 0.01, 2.4),
				Color(0.9, 0.9, 0.9), 0.0, false)
	_build_terrain(parent)
	# 小道具（椅子と箱）
	var prop1 := _box(parent, Vector3(-3, 0.225, -3), Vector3(0.5, 0.45, 0.5), Color(0.45, 0.35, 0.25))
	var prop2 := _box(parent, Vector3(-3.5, 0.25, -7), Vector3(0.5, 0.5, 0.5), Color(0.6, 0.5, 0.35))
	# しゃがみ通路のバー
	var bar := _box(parent, Vector3(-4, 1.35, -16), Vector3(0.3, 0.1, 3), Color(0.7, 0.4, 0.3))
	if hide_props:
		prop1.visible = false
		prop2.visible = false
		bar.visible = false


# 坂・台・階段は90度転換後の進行方向（+X）に置く。勾配0.2、高さ0.64mの
# 薄い板構造にし、正面・側面・斜めのどのカメラでも地形が体を隠さない。
# 階段の見た目は段、当たり判定は坂状の板。
const SLOPE_LANE_Z := -8.8
const TERRAIN_HEIGHT := 0.64


func _build_terrain(parent: Node3D) -> void:
	var slope_len := sqrt(3.2 * 3.2 + TERRAIN_HEIGHT * TERRAIN_HEIGHT)
	var angle := atan2(TERRAIN_HEIGHT, 3.2)
	# 坂: x=1.9..5.1 で高さ0..0.64
	_box(parent, Vector3(3.5, TERRAIN_HEIGHT / 2.0 - 0.04, SLOPE_LANE_Z),
			Vector3(slope_len, 0.08, 2.4), Color(0.6, 0.55, 0.5), angle)
	# 台: x=5.1..6.1、上面0.64
	_box(parent, Vector3(5.6, TERRAIN_HEIGHT - 0.04, SLOPE_LANE_Z),
			Vector3(1.0, 0.08, 2.4), Color(0.6, 0.55, 0.5))
	for px in [5.2, 6.0]:
		for pz in [SLOPE_LANE_Z - 1.1, SLOPE_LANE_Z + 1.1]:
			_box(parent, Vector3(px, TERRAIN_HEIGHT / 2.0, pz),
					Vector3(0.08, TERRAIN_HEIGHT, 0.08), Color(0.5, 0.45, 0.4),
					0.0, false)
	# 階段: x=6.1..9.3 で高さ0.64..0。坂状の板の上に踏み面の板を並べる
	_box(parent, Vector3(7.7, TERRAIN_HEIGHT / 2.0 - 0.04, SLOPE_LANE_Z),
			Vector3(slope_len, 0.08, 2.4), Color(0.55, 0.52, 0.48), -angle)
	for i in 6:
		var cx := 6.1 + (i + 0.5) * (3.2 / 6.0)
		var top := TERRAIN_HEIGHT - 0.2 * (cx - 6.1) + 0.03
		_box(parent, Vector3(cx, top - 0.03, SLOPE_LANE_Z),
				Vector3(0.56, 0.06, 2.4), Color(0.5, 0.5, 0.55), 0.0, false)


# --- 入力再生 ---------------------------------------------------------------

func _start_body_replay(id: String) -> void:
	character.set_body(id)
	_reset_character()
	metrics = {"body": id, "samples": {"walk": [], "run": []},
			"h0_samples": [], "events": {}}
	segments = [
		{"name": "idle", "dur": 5.0, "dir": Vector3.ZERO, "speed": 0.0},
		{"name": "walk", "dur": 6.0, "dir": Vector3(0, 0, -1), "speed": character.walk_speed()},
		{"name": "run", "dur": 6.0, "dir": Vector3(0, 0, -1), "speed": character.run_speed()},
		{"name": "stop", "dur": 3.0, "dir": Vector3.ZERO, "speed": 0.0},
		{"name": "turn90", "dur": 3.0, "dir": Vector3(1, 0, 0), "speed": character.walk_speed()},
		{"name": "turn180", "dur": 3.0, "dir": Vector3(-1, 0, 0), "speed": character.walk_speed()},
		{"name": "backwards", "dur": 4.0, "dir": Vector3(0, 0, 1), "speed": character.walk_speed() * 0.7, "fixed": true},
		{"name": "strafe", "dur": 4.0, "dir": Vector3(1, 0, 0), "speed": character.walk_speed() * 0.7, "fixed": true},
		{"name": "to_slope", "dur": 5.0, "dir": Vector3(1, 0, 0), "speed": character.walk_speed()},
		{"name": "jump", "dur": 2.0, "dir": Vector3.ZERO, "speed": 0.0, "jump": true},
		{"name": "crouch", "dur": 3.0, "dir": Vector3.ZERO, "speed": 0.0, "crouch": true},
	]
	for clip_name in GALLERY:
		segments.append({"name": "gallery:" + clip_name, "dur": 0.9,
				"dir": Vector3.ZERO, "speed": 0.0, "gallery": clip_name})
	seg_idx = 0
	seg_time = 0.0
	_enter_segment()


func _enter_segment() -> void:
	if seg_idx >= segments.size():
		_finish_body_replay()
		return
	var seg: Dictionary = segments[seg_idx]
	seg_time = 0.0
	character.input_direction = seg["dir"]
	character.target_speed = seg["speed"]
	character.facing_fixed = seg.get("fixed", false)
	character.crouching = seg.get("crouch", false)
	if seg["name"] in ["backwards", "strafe"]:
		character.rotation.y = 0.0
	if seg.get("jump", false):
		character.jump()
	if seg.has("gallery"):
		character.play_gallery(seg["gallery"])
	metrics["events"][seg["name"]] = {
		"start_frame": frame, "start_pos": _vec(character.global_position),
		"start_speed": character.actual_speed(), "start_yaw": character.rotation.y}
	if seg["name"] == "to_slope":
		character.global_position = Vector3(1.2, 0.05, SLOPE_LANE_Z)
		character.rotation.y = -PI / 2.0


func _vec(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


func _physics_process(delta: float) -> void:
	frame += 1
	if mode == "pose_probe":
		_run_pose_probe()
	elif mode == "spring":
		_spring_step()
		if capture_dir != "":
			return
		return
	elif mode in ["preview", "gallery"]:
		_preview_step()
		return
	if mode == "manual":
		_manual_step(delta)
		return
	if seg_idx >= segments.size():
		return
	var seg: Dictionary = segments[seg_idx]
	seg_time += delta
	_sample_metrics(seg, delta)
	if seg_time >= seg["dur"]:
		metrics["events"][seg["name"]]["end_frame"] = frame
		metrics["events"][seg["name"]]["end_pos"] = _vec(character.global_position)
		seg_idx += 1
		_enter_segment()


func _sample_metrics(seg: Dictionary, _delta: float) -> void:
	var name: String = seg["name"]
	if name == "idle" and seg_time > 0.5:
		for side in ["l", "r"]:
			metrics["h0_samples"].append(character.ankle_position(side).y)
	if name in ["walk", "run"] and seg_time > 1.0:
		var target: float = seg["speed"]
		if absf(character.actual_speed() - target) <= target * 0.05:
			var h0 := _median(metrics["h0_samples"])
			for side in ["l", "r"]:
				var pos: Vector3 = character.ankle_position(side)
				if pos.y <= h0 + 0.03 and character.is_on_floor():
					var prev: Vector3 = metrics.get("prev_ankle_" + side, pos)
					var vel: Vector3 = (pos - prev) * 60.0
					metrics["samples"][name].append(Vector2(vel.x, vel.z).length())
	for side in ["l", "r"]:
		metrics["prev_ankle_" + side] = character.ankle_position(side)
	# 応答・停止・転換の到達時刻
	var ev: Dictionary = metrics["events"].get(name, {})
	if name == "walk":
		_mark(ev, "reach50", character.actual_speed() >= seg["speed"] * 0.5)
		_mark(ev, "reach90", character.actual_speed() >= seg["speed"] * 0.9)
	if name == "run":
		_mark(ev, "reach50", character.actual_speed() >= seg["speed"] * 0.5)
		_mark(ev, "reach90", character.actual_speed() >= seg["speed"] * 0.9)
	if name == "stop":
		_mark(ev, "stopped", character.actual_speed() < 0.05)
	if name in ["turn90", "turn180"]:
		var dir: Vector3 = seg["dir"]
		var target_yaw := atan2(-dir.x, -dir.z)
		var diff := absf(angle_difference(character.rotation.y, target_yaw))
		_mark(ev, "turned", diff < deg_to_rad(10.0))


func _mark(ev: Dictionary, key: String, cond: bool) -> void:
	if cond and not ev.has(key):
		ev[key] = frame
		ev[key + "_pos"] = _vec(character.global_position)


func _median(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


func _percentile(values: Array, p: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[mini(sorted.size() - 1, int(p * sorted.size()))]


func _finish_body_replay() -> void:
	var ev: Dictionary = metrics["events"]
	var out := {"body": metrics["body"],
			"walk_target": character.walk_speed(),
			"run_target": character.run_speed(),
			"h0": _median(metrics["h0_samples"])}
	for name in ["walk", "run"]:
		var samples: Array = metrics["samples"][name]
		var e: Dictionary = ev[name]
		var dur: float = (e["end_frame"] - e["start_frame"] - 60) / 60.0
		var p0: Array = e["start_pos"]
		var p1: Array = e["end_pos"]
		# 定常区間の実速度は区間全体の変位で近似する
		var dist := Vector2(p1[0] - p0[0], p1[2] - p0[2]).length()
		out[name] = {
			"samples": samples.size(),
			"slip_median": _median(samples),
			"slip_p90": _percentile(samples, 0.9),
			"actual_speed": dist / maxf(0.1, (e["end_frame"] - e["start_frame"]) / 60.0),
			"reach50_s": (e.get("reach50", e["end_frame"]) - e["start_frame"]) / 60.0,
			"reach90_s": (e.get("reach90", e["end_frame"]) - e["start_frame"]) / 60.0,
		}
	var stop: Dictionary = ev["stop"]
	out["stop_time_s"] = (stop.get("stopped", stop["end_frame"]) - stop["start_frame"]) / 60.0
	var sp: Array = stop.get("stopped_pos", stop["end_pos"])
	var s0: Array = stop["start_pos"]
	out["stop_distance_m"] = Vector2(sp[0] - s0[0], sp[2] - s0[2]).length()
	for name in ["turn90", "turn180"]:
		var e2: Dictionary = ev[name]
		out[name + "_s"] = (e2.get("turned", e2["end_frame"]) - e2["start_frame"]) / 60.0
	out["slope_end_y"] = ev["to_slope"]["end_pos"][1]
	results[metrics["body"]] = out
	replay_bodies.pop_front()
	if replay_bodies.is_empty():
		print("EVAL_SUMMARY " + JSON.stringify(results))
		get_tree().quit()
	else:
		_start_body_replay(replay_bodies[0])


# --- 手動操作 ---------------------------------------------------------------

func _manual_step(_delta: float) -> void:
	var input_vec := Vector2.ZERO
	if Input.is_key_pressed(KEY_W): input_vec.y -= 1
	if Input.is_key_pressed(KEY_S): input_vec.y += 1
	if Input.is_key_pressed(KEY_A): input_vec.x -= 1
	if Input.is_key_pressed(KEY_D): input_vec.x += 1
	var basis := Basis(Vector3.UP, cam_yaw)
	var dir := basis * Vector3(input_vec.x, 0, input_vec.y)
	character.input_direction = dir.normalized() if dir.length() > 0 else Vector3.ZERO
	var running := Input.is_key_pressed(KEY_SHIFT)
	character.target_speed = (character.run_speed() if running
			else character.walk_speed()) if dir.length() > 0 else 0.0
	character.facing_fixed = Input.is_key_pressed(KEY_CTRL)
	character.crouching = Input.is_key_pressed(KEY_C)
	var target := character.global_position + Vector3(0, 1.1, 0)
	var offset := Basis(Vector3.UP, cam_yaw) * Vector3(0, 1.6, 5.5)
	camera.look_at_from_position(target + offset, target)


func _unhandled_input(event: InputEvent) -> void:
	if mode != "manual":
		return
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		cam_yaw -= event.relative.x * 0.005
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE: character.jump()
			KEY_Q:
				gallery_idx = (gallery_idx - 1 + GALLERY.size()) % GALLERY.size()
			KEY_E:
				gallery_idx = (gallery_idx + 1) % GALLERY.size()
			KEY_R: character.play_gallery(GALLERY[gallery_idx])
			KEY_1: character.set_body("male_adult")
			KEY_2: character.set_body("female_adult")
			KEY_3: character.set_body("male_muscular")
			KEY_4: character.set_body("female_heavy")
			KEY_5: character.set_body("female_elderly")
			KEY_6: character.set_body("male_slim")
			KEY_H:
				spring_on = not spring_on
				character.set_hair_sway_active(spring_on)
			KEY_T:
				rest_fix_mode = "off" if rest_fix_mode != "off" else "twist"
				character.rest_fix_mode = rest_fix_mode
				character.set_body(character.body_id)


# --- 代表カット・ギャラリー撮影 ---------------------------------------------

var preview_segments: Array = []
var preview_idx := 0
var preview_frame := 0
var capture_index := 0
var next_capture_frame := 0


func _make_gallery_label() -> Label:
	var label := Label.new()
	# 左上で切れないよう余白を取り、背景に依らず読めるよう縁取りを付ける
	label.position = Vector2(24, 16)
	label.add_theme_font_size_override("font_size", 28)
	label.add_theme_color_override("font_color", Color(0.1, 0.1, 0.1))
	label.add_theme_color_override("font_outline_color", Color(0.95, 0.95, 0.95))
	label.add_theme_constant_override("outline_size", 6)
	return label


# ギャラリーの着座クリップ用椅子（見た目のみ、衝突なし）。
# 座面高さ0.45mはクリップの骨盤高さに合わせた。
func _build_gallery_chair(parent: Node3D) -> Node3D:
	var chair := Node3D.new()
	chair.position = Vector3(0, 0, 2)
	parent.add_child(chair)
	var wood := Color(0.45, 0.35, 0.25)
	_box(chair, Vector3(0, 0.42, 0.05), Vector3(0.5, 0.06, 0.45), wood, 0.0, false)
	_box(chair, Vector3(0, 0.72, 0.28), Vector3(0.5, 0.66, 0.06), wood, 0.0, false)
	for lx in [-0.21, 0.21]:
		for lz in [-0.14, 0.24]:
			_box(chair, Vector3(lx, 0.21, lz), Vector3(0.05, 0.42, 0.05), wood, 0.0, false)
	chair.visible = false
	return chair


func _setup_capture() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(960, 540)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	world_root = Node3D.new()
	viewport.add_child(world_root)
	_build_course(world_root, true)
	character = CharacterScene.instantiate()
	character.body_id = body_id
	character.rest_fix_mode = rest_fix_mode
	_apply_spring_setting()
	world_root.add_child(character)
	_reset_character()
	camera = Camera3D.new()
	camera.fov = 50.0
	world_root.add_child(camera)
	camera.current = true
	Engine.max_physics_steps_per_frame = 2
	if capture_dir == "":
		capture_dir = "res://demo/output/" + mode
	DirAccess.make_dir_recursive_absolute(capture_dir if capture_dir.begins_with("/")
			else ProjectSettings.globalize_path(capture_dir))
	if mode == "spring":
		preview_cam = "diag"
		gallery_label = _make_gallery_label()
		viewport.add_child(gallery_label)
		_start_spring_scenario()
	elif mode == "gallery":
		gallery_chair = _build_gallery_chair(world_root)
		preview_cam = "diag"
		gallery_label = _make_gallery_label()
		viewport.add_child(gallery_label)
		preview_segments = []
		for clip_name in GALLERY:
			# Zombie_Riseは開始1.5秒を切る（下記）ため区間もその分短くする
			var frames := 135 if clip_name == "Zombie_Rise" else 180
			preview_segments.append({"name": "gallery:" + clip_name, "frames": frames,
					"dir": Vector3.ZERO, "speed": 0.0, "gallery": clip_name})
	else:
		# 規約シナリオ: 待機→歩行→走行→停止→90度転換→坂→階段。
		# 坂と階段は到達位置で区間を終える。
		preview_segments = [
			{"name": "idle", "frames": 60, "dir": Vector3.ZERO, "speed": 0.0},
			{"name": "walk", "frames": 180, "dir": Vector3(0, 0, -1),
					"speed": character.walk_speed()},
			{"name": "run", "frames": 150, "dir": Vector3(0, 0, -1),
					"speed": character.run_speed()},
			{"name": "stop", "frames": 60, "dir": Vector3.ZERO, "speed": 0.0},
			{"name": "turn90", "frames": 90, "dir": Vector3(1, 0, 0),
					"speed": character.walk_speed()},
			{"name": "slope", "frames": 600, "dir": Vector3(1, 0, 0),
					"speed": character.walk_speed(), "until_x_above": 5.6},
			{"name": "stairs", "frames": 600, "dir": Vector3(1, 0, 0),
					"speed": character.walk_speed(), "until_x_above": 10.1},
		]
	if mode != "spring":
		_apply_preview_segment()


func _apply_preview_segment() -> void:
	if preview_idx >= preview_segments.size():
		get_tree().quit()
		return
	var seg: Dictionary = preview_segments[preview_idx]
	preview_frame = 0
	print("SEGMENT ", seg["name"], " frame=", frame,
			" pos=", character.global_position)
	if seg.has("gallery"):
		character.global_position = Vector3(0, 0.05, 2)
		character.rotation = Vector3.ZERO
		character.velocity = Vector3.ZERO
		character.play_gallery(seg["gallery"])
		# ギャラリーの期限は実時間で切れるため、固定フレーム進行の撮影では
		# 区間の途中で待機へ戻ってしまう。撮影中は期限を無効化し、
		# 区間いっぱいクリップを再生する。
		character._gallery_until = INF
		if gallery_chair:
			gallery_chair.visible = seg["gallery"] == "Sitting Writing"
		if seg["gallery"] == "Zombie_Rise":
			# 開始約1.5秒は体が地面に埋まって手だけ出るため、
			# 体が出てきた時点から再生する
			character._player.seek(1.5, true)
		gallery_label.text = seg["gallery"]
	character.input_direction = seg["dir"]
	character.target_speed = seg["speed"]


func _preview_step() -> void:
	if preview_idx >= preview_segments.size():
		return
	preview_frame += 1
	var seg: Dictionary = preview_segments[preview_idx]
	var done := preview_frame >= int(seg["frames"])
	if seg.has("until_x_above") and preview_frame > 30 \
			and character.global_position.x >= float(seg["until_x_above"]):
		done = true
	if done:
		preview_idx += 1
		_apply_preview_segment()


func _process(_delta: float) -> void:
	if mode not in ["preview", "gallery", "spring"]:
		return
	if capture_dir == "":
		return
	var target := character.global_position + Vector3(0, 1.1, 0)
	# 体が画面高さの4〜6割になる距離（評価の共通カメラ5.5mからの逸脱。
	# READMEに明記）。対象点1.1mとFOV 50は規約どおり。
	var offset := Vector3(0, 0.31, -3.4)
	if preview_cam == "side":
		offset = Vector3(3.4, 0.31, 0)
	elif preview_cam == "diag":
		offset = Vector3(2.4, 0.8, 2.4)
	if mode == "spring":
		# 髪が見える距離まで寄せる（背面斜め）
		target = character.global_position + Vector3(0, 1.25, 0)
		offset = Vector3(2.2, 0.9, 2.6)
	camera.global_position = target + offset
	camera.look_at(target)
	if capture_dir != "" and frame >= next_capture_frame:
		# 画面の提示に依存せず、SubViewportを強制描画して保存する。
		RenderingServer.force_draw(false)
		var img := viewport.get_texture().get_image()
		img.save_png(capture_dir.path_join("frame%08d.png" % capture_index))
		capture_index += 1
		next_capture_frame = frame + capture_stride


# --- 静止姿勢差の計測 ---------------------------------------------------------
# 体の静止姿勢とクリップ側骨格の静止姿勢の差を、骨方向の差（swing）と
# 骨軸まわりのねじれ（twist）に分けて測る。あわせて代表クリップの
# 固定位相で手・肘・足・胴体・指の姿勢を測る。POSE_PROBE {json} を出す。

const PROBE_BONES := ["pelvis", "spine_01", "spine_03", "neck_01", "head",
		"clavicle_l", "upperarm_l", "lowerarm_l", "hand_l",
		"thigh_l", "calf_l", "foot_l", "ball_l"]
const PROBE_CLIPS := ["Idle_Subtle", "Walk_Relaxed", "Sitting Writing", "Pick Up"]


func _rest_diff(body_basis: Basis, src_basis: Basis) -> Dictionary:
	var yb := body_basis.y.normalized()
	var yc := src_basis.y.normalized()
	var swing := rad_to_deg(yb.angle_to(yc))
	# 体の骨方向をクリップ側へ最短弧で合わせた残りがねじれになる
	var align := Basis(Quaternion(yb, yc))
	var residual := (align * body_basis).inverse() * src_basis
	var twist := rad_to_deg(atan2(residual.z.x, residual.x.x))
	var total := rad_to_deg(Quaternion(body_basis).angle_to(Quaternion(src_basis)))
	return {"swing_deg": swing, "twist_deg": twist, "total_deg": total}


func _angle_between(a: Vector3, b: Vector3) -> float:
	if a.length() < 0.0001 or b.length() < 0.0001:
		return 0.0
	return rad_to_deg(a.normalized().angle_to(b.normalized()))


func _probe_pose(clip_name: String, phase: float) -> Dictionary:
	var pos := {}
	for bone in ["pelvis", "neck_01", "upperarm_l", "lowerarm_l", "hand_l",
			"upperarm_r", "lowerarm_r", "hand_r", "foot_l", "ball_l",
			"foot_r", "ball_r"]:
		pos[bone] = character.sample_bone_position(clip_name, phase, bone)
	var out := {}
	# 前方は -Z。手が肩より後ろにあると正になる
	out["hand_behind_shoulder_m"] = snappedf(
			(pos["hand_l"].z - pos["upperarm_l"].z
			+ pos["hand_r"].z - pos["upperarm_r"].z) * 0.5, 0.001)
	out["hand_height_m"] = snappedf((pos["hand_l"].y + pos["hand_r"].y) * 0.5, 0.001)
	out["elbow_angle_deg"] = snappedf((_angle_between(
			pos["lowerarm_l"] - pos["upperarm_l"], pos["hand_l"] - pos["lowerarm_l"])
			+ _angle_between(pos["lowerarm_r"] - pos["upperarm_r"],
			pos["hand_r"] - pos["lowerarm_r"])) * 0.5, 0.1)
	# 足の向き（つま先方向の水平角）。体の前方 -Z が0度
	var toe: Vector3 = pos["ball_l"] - pos["foot_l"]
	out["foot_yaw_deg"] = snappedf(rad_to_deg(atan2(toe.x, -toe.z)), 0.1)
	var trunk: Vector3 = pos["neck_01"] - pos["pelvis"]
	out["trunk_pitch_deg"] = snappedf(rad_to_deg(atan2(-trunk.z, trunk.y)), 0.1)
	out["pelvis_height_m"] = snappedf(pos["pelvis"].y, 0.001)
	# 指の屈曲（人差し指・中指の関節角の合計、両手平均）
	var curl := 0.0
	for side in ["l", "r"]:
		for finger in ["index", "middle"]:
			var a: Vector3 = character.sample_bone_position(
					clip_name, phase, finger + "_01_" + side)
			var b: Vector3 = character.sample_bone_position(
					clip_name, phase, finger + "_02_" + side)
			var c: Vector3 = character.sample_bone_position(
					clip_name, phase, finger + "_03_" + side)
			curl += _angle_between(b - a, c - b)
	out["finger_curl_deg"] = snappedf(curl * 0.5, 0.1)
	return out


func _run_pose_probe() -> void:
	character = CharacterScene.instantiate()
	character.rest_fix_mode = rest_fix_mode
	character.hair_sway_enabled = false
	add_child(character)
	var result := {"rest_fix_mode": rest_fix_mode}
	for id in character.BODY_IDS:
		character.set_body(id)
		var entry := {"rest": {}, "poses": {}}
		for bone in PROBE_BONES:
			var d := _rest_diff(character.body_rest_basis(bone),
					character.source_rest_basis(bone))
			entry["rest"][bone] = {
				"swing_deg": snappedf(d["swing_deg"], 0.1),
				"twist_deg": snappedf(d["twist_deg"], 0.1),
				"total_deg": snappedf(d["total_deg"], 0.1)}
		entry["pelvis_rest_height_m"] = snappedf(
				character.body_rest_position("pelvis").y, 0.001)
		entry["source_pelvis_rest_height_m"] = snappedf(
				character.source_rest_position("pelvis").y, 0.001)
		for clip_name in PROBE_CLIPS:
			entry["poses"][clip_name] = {}
			for phase in [0.0, 0.25, 0.5, 0.75]:
				entry["poses"][clip_name][str(phase)] = _probe_pose(clip_name, phase)
		result[id] = entry
	print("POSE_PROBE " + JSON.stringify(result))
	get_tree().quit()


# --- 髪の揺れ物シナリオ -------------------------------------------------------
# 待機→歩行→走行→停止→90度転換→180度転換→ジャンプ→しゃがみを
# 同一入力で再生し、本体軌跡を測る。揺れの量はON/OFF撮影の
# 画像差分（tools/spring_report.py）で測る。SpringBoneの結果は
# 骨姿勢ゲッターに反映されず描画側にしか現れないため。
# --spring=off では髪骨自体を作らないため、現行と同一の対照になる。

var spring_segments: Array = []
var spring_idx := 0
var spring_frame := 0
var spring_trajectory: Array = []


func _apply_spring_setting() -> void:
	# 通常起動と揺れ物シナリオだけ有効。入力再生・代表カット・
	# ギャラリーはベースラインを変えないため無効にする。
	character.hair_sway_enabled = spring_on and mode in ["manual", "spring"]
	character.hair_stiffness_scale = spring_stiffness
	character.hair_drag_override = spring_drag


func _start_spring_scenario() -> void:
	_reset_character()
	character.reset_hair_sway()
	spring_segments = [
		{"name": "idle", "frames": 120, "dir": Vector3.ZERO, "speed": 0.0},
		{"name": "walk", "frames": 240, "dir": Vector3(0, 0, -1),
			"speed": character.walk_speed()},
		{"name": "run", "frames": 240, "dir": Vector3(0, 0, -1),
			"speed": character.run_speed()},
		{"name": "stop", "frames": 180, "dir": Vector3.ZERO, "speed": 0.0},
		{"name": "turn90", "frames": 180, "dir": Vector3(1, 0, 0),
			"speed": character.walk_speed()},
		{"name": "turn180", "frames": 180, "dir": Vector3(-1, 0, 0),
			"speed": character.walk_speed()},
		{"name": "jump", "frames": 180, "dir": Vector3.ZERO, "speed": 0.0,
			"jump": true},
		{"name": "crouch", "frames": 120, "dir": Vector3.ZERO, "speed": 0.0,
			"crouch": true},
	]
	spring_idx = 0
	_enter_spring_segment()


func _enter_spring_segment() -> void:
	if spring_idx >= spring_segments.size():
		_finish_spring_scenario()
		return
	var seg: Dictionary = spring_segments[spring_idx]
	spring_frame = 0
	character.input_direction = seg["dir"]
	character.target_speed = seg["speed"]
	character.crouching = seg.get("crouch", false)
	if seg.get("crouch", false):
		character.stop_gallery()
	if seg.get("jump", false):
		character.jump()
	if gallery_label:
		gallery_label.text = seg["name"] + (" spring on" if spring_on
				else " spring off")
	print("SEGMENT ", seg["name"], " frame=", frame)


func _spring_step() -> void:
	if spring_idx >= spring_segments.size():
		return
	var seg: Dictionary = spring_segments[spring_idx]
	spring_frame += 1
	# 着地クリップの期限は実時間で切れるため、固定フレーム進行では
	# 区間いっぱい再生するよう無効化する（撮影の決定性のため）
	if seg["name"] == "jump" and character.gallery_clip != "":
		character._gallery_until = INF
	if spring_frame >= int(seg["frames"]):
		spring_trajectory.append({"segment": seg["name"],
			"pos": _vec(character.global_position),
			"yaw": snappedf(character.rotation.y, 0.0001)})
		spring_idx += 1
		_enter_spring_segment()


func _finish_spring_scenario() -> void:
	var out := {"body": body_id, "spring_on": spring_on,
		"stiffness_scale": spring_stiffness, "drag": spring_drag,
		"has_hair_sway": character.has_hair_sway(),
		"trajectory": spring_trajectory}
	print("SPRING_SUMMARY " + JSON.stringify(out))
	get_tree().quit()
