extends Node3D
## 評価コース兼デモ。手動操作、入力再生（--replay）、
## 代表カット撮影（--preview --camera=front|side|diag --capture=<dir>）。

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
var viewport: SubViewport
var preview_world: Node3D


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for a in args:
		if a == "--replay":
			mode = "replay"
		elif a == "--replay-all":
			mode = "replay_all"
		elif a == "--preview":
			mode = "preview"
		elif a.begins_with("--camera="):
			preview_cam = a.trim_prefix("--camera=")
		elif a.begins_with("--capture="):
			capture_dir = a.trim_prefix("--capture=")
		elif a.begins_with("--body="):
			body_id = a.trim_prefix("--body=")
	if mode == "preview":
		_setup_preview()
	else:
		_build_course(self)
		character = CharacterScene.instantiate()
		character.body_id = body_id
		add_child(character)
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
		rot_x := 0.0) -> void:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation.x = rot_x
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	box.material = mat
	mesh.mesh = box
	body.add_child(mesh)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	body.add_child(col)
	parent.add_child(body)


func _build_course(parent: Node3D) -> void:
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
	parent.add_child(sun)
	# 地面（直線レーン＋転換広場）
	_box(parent, Vector3(0, -0.05, -30), Vector3(16, 0.1, 90), Color(0.55, 0.6, 0.55))
	# 坂（z=-52から-58へ上り、高さ1.2m）
	var slope_len := sqrt(6.0 * 6.0 + 1.2 * 1.2)
	_box(parent, Vector3(0, 0.55, -55), Vector3(4, 0.1, slope_len),
			Color(0.6, 0.55, 0.5), atan2(1.2, 6.0))
	_box(parent, Vector3(0, 0.55, -60), Vector3(4, 1.1, 4), Color(0.6, 0.55, 0.5))
	# 階段（見た目は段、当たり判定は坂）
	for i in 6:
		_box(parent, Vector3(3.5, 0.1 + i * 0.2, -52.5 - i * 0.9),
				Vector3(2.4, 0.2 + i * 0.4, 0.9), Color(0.5, 0.5, 0.55))
	_box(parent, Vector3(3.5, 0.55, -55), Vector3(2.4, 0.1, slope_len),
			Color(0.5, 0.5, 0.55, 0.0), atan2(1.2, 6.0))
	# 小道具（椅子と箱）
	_box(parent, Vector3(2.5, 0.225, -6), Vector3(0.5, 0.45, 0.5), Color(0.45, 0.35, 0.25))
	_box(parent, Vector3(-2.5, 0.25, -6), Vector3(0.5, 0.5, 0.5), Color(0.6, 0.5, 0.35))
	# しゃがみ通路のバー
	_box(parent, Vector3(0, 1.35, -46), Vector3(3, 0.1, 0.3), Color(0.7, 0.4, 0.3))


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
		{"name": "to_slope", "dur": 11.0, "dir": Vector3(0, 0, -1), "speed": character.walk_speed()},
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
		character.global_position = Vector3(0, 0.05, -48)
		character.rotation.y = 0.0


func _vec(v: Vector3) -> Array:
	return [v.x, v.y, v.z]


func _physics_process(delta: float) -> void:
	frame += 1
	if mode == "preview":
		_preview_step(delta)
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


# --- 代表カット撮影 ---------------------------------------------------------

var preview_segments: Array = []
var preview_idx := 0
var preview_time := 0.0
var capture_frame := 0


func _setup_preview() -> void:
	# 撮影はGodotの--write-movieで行うため、通常の描画経路を使う
	_build_course(self)
	character = CharacterScene.instantiate()
	character.body_id = body_id
	add_child(character)
	_reset_character()
	camera = Camera3D.new()
	camera.fov = 50.0
	add_child(camera)
	camera.make_current()
	preview_segments = [
		{"dur": 1.0, "dir": Vector3.ZERO, "speed": 0.0},
		{"dur": 3.0, "dir": Vector3(0, 0, -1), "speed": character.walk_speed()},
		{"dur": 3.0, "dir": Vector3(0, 0, -1), "speed": character.run_speed()},
		{"dur": 1.5, "dir": Vector3.ZERO, "speed": 0.0},
		{"dur": 2.5, "dir": Vector3(1, 0, 0), "speed": character.walk_speed()},
	]
	_apply_preview_segment()


func _apply_preview_segment() -> void:
	if preview_idx >= preview_segments.size():
		get_tree().quit()
		return
	var seg: Dictionary = preview_segments[preview_idx]
	preview_time = 0.0
	character.input_direction = seg["dir"]
	character.target_speed = seg["speed"]


func _preview_step(delta: float) -> void:
	if preview_idx >= preview_segments.size():
		return
	preview_time += delta
	var target := character.global_position + Vector3(0, 1.1, 0)
	var offset := Vector3(0, 0.5, -5.5)
	if preview_cam == "side":
		offset = Vector3(5.5, 0.5, 0)
	elif preview_cam == "diag":
		offset = Vector3(3.9, 1.3, 3.9)
	camera.look_at_from_position(target + offset, target)
	if preview_time >= preview_segments[preview_idx]["dur"]:
		preview_idx += 1
		_apply_preview_segment()


