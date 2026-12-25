extends Node
## 評価コース兼デモ。入力再生、代表カット・ギャラリー撮影、自由操作を持つ。
## 描画はSubViewport内で行い、撮影時は強制描画でフレームを取り出すため、
## 画面ロック中でも撮れる。

const CharacterScript := preload("res://character/character.gd")
const WALK_SPEED := 1.05
const RUN_SPEED := 4.2
const DT := 1.0 / 60.0
# 録画カメラは評価規約のオフセットにこの倍率を掛けて寄せる（距離のみ規約から逸脱）
const PREVIEW_CAMERA_SCALE := 0.65
# 椅子の座面中心は着座アンカーから向きと反対へこの距離に置く
const SEAT_ANCHOR_OFFSET := 0.28

var _viewport: SubViewport
var _world: Node3D
var _camera: Camera3D
var _character: Node3D
var _hud: Label
var _label: Label
var _args := {}
var _demo_camera_yaw := 0.0
var _demo_camera_pitch := 0.35
var _tab_was_pressed := false
var _chair: Node3D
var _crate: MeshInstance3D
var _crate_pos := Vector3(0, 0.3, -6)
var _crate_yaw := 0.0
var _preview_step := 0
var _preview_frame := 1
var _preview_camera := "side"
var _preview_capture := ""
var _preview_gallery := false
var _script: Array = []
var _script_index := 0
var _script_step := 0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			var parts := arg.trim_prefix("--").split("=", false, 1)
			_args[parts[0]] = parts[1]
		elif arg.begins_with("--"):
			_args[arg.trim_prefix("--")] = "true"
	_build_scene()
	_character.mode = _args.get("mode", "hybrid")
	if _args.has("foot-ik"):
		_character.foot_ik_enabled = _args["foot-ik"] != "off"
	if _args.has("head-pitch"):
		_character.head_pitch_deg = float(_args["head-pitch"])
	if _args.has("threads"):
		_character.search_threads = int(_args["threads"])
	_character.setup()
	if _args.has("replay"):
		_run_replay()
	elif _args.has("preview") or _args.has("gallery"):
		_run_preview()
	else:
		_hud.visible = true
		_character.reset_character(Vector3(0, 0, 10), 0.0)
		_place_props_for_demo()


func _build_scene() -> void:
	var container := SubViewportContainer.new()
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.stretch = true
	add_child(container)
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(960, 540)
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	container.add_child(_viewport)
	_world = Node3D.new()
	_viewport.add_child(_world)
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.72, 0.82)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.75, 0.78, 0.82)
	env.ambient_light_energy = 0.9
	environment.environment = env
	_world.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	_world.add_child(sun)
	_camera = Camera3D.new()
	_camera.fov = 50.0
	_camera.current = true
	_world.add_child(_camera)
	_build_course()
	_character = CharacterScript.new()
	_world.add_child(_character)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_color_override("font_color", Color.WHITE)
	_hud.add_theme_color_override("font_shadow_color", Color.BLACK)
	_hud.add_theme_constant_override("shadow_offset_x", 1)
	_hud.add_theme_constant_override("shadow_offset_y", 1)
	_hud.visible = false
	add_child(_hud)
	_label = Label.new()
	_label.position = Vector2(16, 500)
	_label.add_theme_font_size_override("font_size", 28)
	_label.add_theme_color_override("font_color", Color.WHITE)
	_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_label.add_theme_constant_override("shadow_offset_x", 2)
	_label.add_theme_constant_override("shadow_offset_y", 2)
	_label.visible = false
	_viewport.add_child(_label)


func _box(parent: Node3D, pos: Vector3, size: Vector3, color: Color, rot_z := 0.0) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	instance.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.95
	instance.material_override = mat
	instance.position = pos
	instance.rotation.z = rot_z
	parent.add_child(instance)
	return instance


func _build_course() -> void:
	_box(_world, Vector3(0, -0.05, 0), Vector3(90, 0.1, 90), Color(0.42, 0.46, 0.42))
	for i in range(-20, 21, 2):
		_box(_world, Vector3(i, 0.002, 0), Vector3(0.03, 0.004, 44), Color(0.36, 0.4, 0.36))
		_box(_world, Vector3(0, 0.002, i), Vector3(44, 0.004, 0.03), Color(0.36, 0.4, 0.36))
	# 坂 x=8..12（高さ0.8）、台 x=12..14、階段 x=14..17.2（8段）
	var slope_length := sqrt(4.0 * 4.0 + 0.8 * 0.8)
	_box(_world, Vector3(10, 0.36, -6), Vector3(slope_length, 0.1, 6),
		Color(0.55, 0.5, 0.45), atan2(0.8, 4.0))
	_box(_world, Vector3(13, 0.4, -6), Vector3(2, 0.8, 6), Color(0.55, 0.5, 0.45))
	for step in 8:
		var height := 0.8 - 0.1 * (step + 1)
		_box(_world, Vector3(14.2 + 0.4 * step, height * 0.5, -6),
			Vector3(0.4, height, 6), Color(0.6, 0.55, 0.5))
	# 椅子（座面高0.45）と押す木箱
	_chair = Node3D.new()
	_world.add_child(_chair)
	_box(_chair, Vector3(0, 0.45, 0), Vector3(0.45, 0.05, 0.45), Color(0.5, 0.35, 0.2))
	_box(_chair, Vector3(0, 0.75, 0.22), Vector3(0.45, 0.65, 0.05), Color(0.5, 0.35, 0.2))
	for sx in [-0.19, 0.19]:
		for sz in [-0.19, 0.19]:
			_box(_chair, Vector3(sx, 0.22, sz), Vector3(0.04, 0.45, 0.04), Color(0.4, 0.28, 0.16))
	_crate = _box(_world, _crate_pos, Vector3(0.6, 0.6, 0.6), Color(0.65, 0.5, 0.35))


func terrain_height(x: float, z: float) -> float:
	if z < -9.0 or z > -3.0:
		return 0.0
	if x < 8.0:
		return 0.0
	if x < 12.0:
		return (x - 8.0) / 4.0 * 0.8
	if x < 14.0:
		return 0.8
	if x < 17.2:
		var step := int((x - 14.0) / 0.4)
		return maxf(0.8 - 0.1 * (step + 1), 0.0)
	return 0.0


func _place_chair(anchor_pos: Vector3, anchor_yaw: float) -> void:
	var forward := Vector3(-sin(anchor_yaw), 0, -cos(anchor_yaw))
	_chair.position = anchor_pos - forward * SEAT_ANCHOR_OFFSET
	_chair.rotation.y = anchor_yaw


func _place_props_for_demo() -> void:
	_place_chair(Vector3(2, 0, 6), 0.0)
	_crate_pos = Vector3(-2, 0.3, 4)
	_crate.position = _crate_pos


func _step_character() -> void:
	_character.update_character(DT)
	_character.position.y = terrain_height(_character.position.x, _character.position.z)
	_character.refresh_fk()
	if _character.posture == "push":
		_crate_pos = _character.push_crate_pos
		_crate.position = _crate_pos


func _physics_process(_delta: float) -> void:
	if _args.has("preview") or _args.has("gallery"):
		_preview_physics()
		return
	if _args.has("replay"):
		return
	if Input.is_key_pressed(KEY_Q):
		_demo_camera_yaw += 1.6 * DT
	if Input.is_key_pressed(KEY_E) and Input.is_key_pressed(KEY_SHIFT):
		_demo_camera_yaw -= 1.6 * DT
	if Input.is_physical_key_pressed(KEY_TAB) and not _tab_was_pressed:
		_character.mode = "state" if _character.mode == "hybrid" else "hybrid"
		_character.reset_character(_character.position, _character.facing_yaw)
	_tab_was_pressed = Input.is_physical_key_pressed(KEY_TAB)
	if Input.is_key_pressed(KEY_R):
		_character.reset_character(Vector3(0, 0, 10), 0.0)
		_place_props_for_demo()
	if Input.is_key_pressed(KEY_C):
		_character.request_crouch(_character.posture != "crouch")
	if Input.is_key_pressed(KEY_E) and not Input.is_key_pressed(KEY_SHIFT):
		if _character.posture == "seated":
			_character.request_stand()
		elif _character.posture == "push":
			_character.stop_push()
		elif _character.posture == "carry":
			_character.drop_carry()
		elif _character.position.distance_to(_chair.position) < 1.5:
			var anchor := _chair.position + Vector3(-sin(_chair.rotation.y), 0,
					-cos(_chair.rotation.y)) * SEAT_ANCHOR_OFFSET
			_character.request_sit(anchor, _chair.rotation.y)
		elif _character.position.distance_to(_crate_pos) < 1.2:
			_character.request_push(_crate_pos, _crate_yaw)
		else:
			_character.request_carry()
	var input_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_W):
		input_dir.y -= 1.0
	if Input.is_key_pressed(KEY_S):
		input_dir.y += 1.0
	if Input.is_key_pressed(KEY_A):
		input_dir.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		input_dir.x += 1.0
	var speed := RUN_SPEED if Input.is_key_pressed(KEY_SHIFT) else WALK_SPEED
	if _character.posture == "crouch":
		speed = 0.56
	elif _character.posture == "carry":
		speed = 0.63
	elif _character.posture == "push":
		speed = 0.20
	var vel := Vector3.ZERO
	if input_dir.length() > 0.01:
		input_dir = input_dir.normalized()
		var forward := Vector3(-sin(_demo_camera_yaw), 0, -cos(_demo_camera_yaw))
		var right := Vector3(cos(_demo_camera_yaw), 0, -sin(_demo_camera_yaw))
		vel = (right * input_dir.x - forward * input_dir.y) * speed
	_character.set_input(vel, _character.facing_yaw, false)
	_step_character()
	var target: Vector3 = _character.position + Vector3(0, 1.1, 0)
	var offset := Vector3(
		sin(_demo_camera_yaw) * cos(_demo_camera_pitch),
		sin(_demo_camera_pitch),
		cos(_demo_camera_yaw) * cos(_demo_camera_pitch)) * 6.0
	_camera.current = true
	_camera.position = target + offset
	_camera.look_at(target, Vector3.UP)
	_hud.text = "mode: %s posture: %s  WASD / Shift run / C crouch / E action / Tab mode / R reset\nMotion data: Open Motion Project by ACCAD/The Ohio State University, CC BY 3.0" % [_character.mode, _character.posture]


# --- 入力再生 ---

func _movement_segments() -> Array:
	var north := Vector3(0, 0, -1)
	var south := Vector3(0, 0, 1)
	var east := Vector3(1, 0, 0)
	return [
		{"name": "idle", "duration": 5.0, "vel": Vector3.ZERO, "reset": Vector3.ZERO, "yaw": 0.0},
		{"name": "walk", "duration": 6.0, "vel": north * WALK_SPEED},
		{"name": "run", "duration": 6.0, "vel": north * RUN_SPEED},
		{"name": "stop", "duration": 5.0, "vel": Vector3.ZERO},
		{"name": "walk_pre_turn90", "duration": 3.0, "vel": north * WALK_SPEED,
			"reset": Vector3.ZERO, "yaw": 0.0},
		{"name": "turn90", "duration": 4.0, "vel": east * WALK_SPEED},
		{"name": "walk_pre_turn180", "duration": 3.0, "vel": north * WALK_SPEED,
			"reset": Vector3.ZERO, "yaw": 0.0},
		{"name": "turn180", "duration": 5.0, "vel": south * WALK_SPEED},
		{"name": "idle2", "duration": 1.0, "vel": Vector3.ZERO,
			"reset": Vector3.ZERO, "yaw": 0.0},
		{"name": "backward", "duration": 3.0, "vel": south * 0.8, "facing": 0.0},
		{"name": "side", "duration": 3.0, "vel": east * 0.8, "facing": 0.0},
		{"name": "stop2", "duration": 2.0, "vel": Vector3.ZERO},
		{"name": "course", "duration": 18.0, "vel": east * WALK_SPEED,
			"reset": Vector3(2, 0, -6), "yaw": -PI / 2.0},
	]


func _daily_script() -> Array:
	var north := Vector3(0, 0, -1)
	return [
		{"name": "daily_idle", "duration": 2.0, "vel": Vector3.ZERO,
			"reset": Vector3(0, 0, 8), "yaw": 0.0, "label": "待機"},
		{"name": "daily_walk", "duration": 4.0, "vel": north * WALK_SPEED, "label": "歩行（MM）"},
		{"name": "daily_stop", "duration": 2.0, "vel": Vector3.ZERO, "label": "停止"},
		{"name": "crouch_on", "duration": 1.0, "vel": Vector3.ZERO,
			"action": "crouch_on", "label": "しゃがむ"},
		{"name": "crouch_walk", "duration": 3.0, "vel": north * 0.56, "label": "しゃがみ移動"},
		{"name": "crouch_off", "duration": 1.0, "vel": Vector3.ZERO,
			"action": "crouch_off", "label": "立つ"},
		{"name": "daily_walk2", "duration": 2.0, "vel": north * WALK_SPEED, "label": "歩行（MM）"},
		{"name": "daily_stop2", "duration": 2.0, "vel": Vector3.ZERO, "label": "停止"},
		{"name": "sit", "duration": 3.0, "vel": Vector3.ZERO,
			"action": "sit", "label": "座る"},
		{"name": "seated", "duration": 3.0, "vel": Vector3.ZERO, "label": "座って話す"},
		{"name": "stand_up", "duration": 3.0, "vel": Vector3.ZERO,
			"action": "stand_up", "label": "立つ"},
		{"name": "daily_walk3", "duration": 2.0, "vel": north * WALK_SPEED, "label": "歩行（MM）"},
		{"name": "daily_stop3", "duration": 2.0, "vel": Vector3.ZERO, "label": "停止"},
		{"name": "push_on", "duration": 1.0, "vel": Vector3.ZERO,
			"action": "push_on", "label": "押す準備"},
		{"name": "push", "duration": 5.0, "vel": north * 0.20, "label": "押す"},
		{"name": "push_off", "duration": 1.0, "vel": Vector3.ZERO,
			"action": "push_off", "label": "押す終了"},
		{"name": "carry_on", "duration": 2.0, "vel": Vector3.ZERO,
			"action": "carry_on", "label": "拾う"},
		{"name": "carry_walk", "duration": 4.0, "vel": north * 0.63, "label": "運ぶ"},
		{"name": "carry_off", "duration": 2.0, "vel": Vector3.ZERO,
			"action": "carry_off", "label": "置く"},
		{"name": "daily_end", "duration": 2.0, "vel": Vector3.ZERO, "label": "待機"},
	]


func _apply_script_action(segment: Dictionary) -> void:
	if not segment.has("action"):
		return
	match segment["action"]:
		"crouch_on":
			_character.request_crouch(true)
		"crouch_off":
			_character.request_crouch(false)
		"sit":
			var anchor := Vector3(0, 0, _character.position.z)
			_place_chair(anchor, 0.0)
			_character.request_sit(anchor, 0.0)
		"stand_up":
			_character.request_stand()
		"push_on":
			var forward := Vector3(-sin(_character.facing_yaw), 0, -cos(_character.facing_yaw))
			_crate_pos = _character.position + forward * 0.75 + Vector3(0, 0.3, 0)
			_crate_yaw = _character.facing_yaw
			_crate.position = _crate_pos
			_character.request_push(_crate_pos, _crate_yaw)
		"push_off":
			_character.stop_push()
		"carry_on":
			_crate_pos += Vector3(2.5, 0, 0)
			_crate.position = _crate_pos
			_character.request_carry()
		"carry_off":
			_character.drop_carry()


func _run_segments(segments: Array, records: Dictionary) -> float:
	var total_time := 0.0
	for segment in segments:
		if segment.has("reset"):
			_character.reset_character(segment["reset"], segment.get("yaw", 0.0))
		_apply_script_action(segment)
		var vel: Vector3 = segment["vel"]
		var use_facing: bool = segment.has("facing")
		_character.set_input(vel, segment.get("facing", 0.0), use_facing)
		var frames: Array = []
		var steps := int(round(segment["duration"] / DT))
		for i in steps:
			_step_character()
			total_time += DT
			frames.append({
				"t": (i + 1) * DT,
				"pos": _character.position,
				"speed": Vector2(_character.velocity.x, _character.velocity.z).length(),
				"facing": _character.facing_yaw,
				"ankle_l": _character.ankle_left,
				"ankle_r": _character.ankle_right,
				"wrist_l": _character.wrist_left,
				"wrist_r": _character.wrist_right,
				"pelvis": _character.pelvis_position,
				"posture": _character.posture,
				"crate": _crate_pos, "crate_yaw": _crate_yaw,
			})
		records[segment["name"]] = frames
		if _args.has("debug"):
			print("SEG ", segment["name"], " pos=", _character.position,
				" facing_deg=", rad_to_deg(_character.facing_yaw),
				" posture=", _character.posture,
				" clip=", _character.current_clip_name(), " ankle=", _character.ankle_left, " wrist=", _character.wrist_left, " pelvis=", _character.pelvis_position, " crate=", _crate_pos)
	return total_time


func _run_mode_replay(mode: String) -> Dictionary:
	_character.mode = mode
	_character.switch_events.clear()
	_character.transition_events.clear()
	_character.action_log.clear()
	_character.search_count = 0
	_character.search_total_usec = 0
	_character.search_max_usec = 0
	_character.physics_frames = 0
	_character.pose_jump_samples.clear()
	_character.pose_normal_samples.clear()
	_character.root_jump_samples.clear()
	_character.yaw_jump_samples.clear()
	_character._dwell_times.clear()
	_character.request_timeouts = 0
	var records := {}
	var total_time := _run_segments(_movement_segments(), records)
	if mode != "mm":
		total_time += _run_segments(_daily_script(), records)
	return _compute_metrics(mode, records, total_time)


func _median(values: Array) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


func _percentile(values: Array, ratio: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[clampi(int(ratio * sorted.size()), 0, sorted.size() - 1)]


func _foot_slip(frames: Array, h0: float, target_speed: float) -> Dictionary:
	var samples: Array = []
	for i in range(1, frames.size()):
		var frame: Dictionary = frames[i]
		if frame["t"] < 1.0:
			continue
		if abs(frame["speed"] - target_speed) > target_speed * 0.05:
			continue
		for key in ["ankle_l", "ankle_r"]:
			var ankle: Vector3 = frame[key]
			if ankle.y <= h0 + 0.03:
				var prev: Vector3 = frames[i - 1][key]
				var slip := Vector2(ankle.x - prev.x, ankle.z - prev.z).length() / DT
				samples.append(slip)
	if samples.size() < 100:
		return {"status": "計測不能（サンプル不足）", "samples": samples.size()}
	return {"median": _median(samples), "p90": _percentile(samples, 0.9),
			"samples": samples.size()}


func _response_time(frames: Array, threshold: float) -> float:
	for frame in frames:
		if frame["speed"] >= threshold:
			return frame["t"]
	return -1.0


func _actual_speed(frames: Array) -> float:
	var start: Dictionary = frames[0]
	for frame in frames:
		if frame["t"] >= 1.0:
			start = frame
			break
	var end: Dictionary = frames[frames.size() - 1]
	var duration: float = end["t"] - start["t"]
	if duration <= 0.0:
		return 0.0
	var displacement: Vector3 = end["pos"] - start["pos"]
	return Vector2(displacement.x, displacement.z).length() / duration


func _segment_distance(frames: Array) -> float:
	var start: Vector3 = frames[0]["pos"]
	var end: Vector3 = frames[frames.size() - 1]["pos"]
	return Vector2(end.x - start.x, end.z - start.z).length()


func _compute_metrics(mode: String, records: Dictionary, total_time: float) -> Dictionary:
	var ankle_heights: Array = []
	for frame in records["idle"]:
		if frame["t"] > 0.5:
			ankle_heights.append(frame["ankle_l"].y)
			ankle_heights.append(frame["ankle_r"].y)
	var h0 := _median(ankle_heights)
	var stop_time := -1.0
	var stop_distance := 0.0
	var sustain := 0
	var path := 0.0
	var stop_frames: Array = records["stop"]
	for i in range(1, stop_frames.size()):
		var prev: Vector3 = stop_frames[i - 1]["pos"]
		var pos: Vector3 = stop_frames[i]["pos"]
		path += Vector2(pos.x - prev.x, pos.z - prev.z).length()
		if stop_frames[i]["speed"] < 0.05:
			sustain += 1
			if sustain >= 15 and stop_time < 0.0:
				stop_time = stop_frames[i]["t"]
				stop_distance = path
		else:
			sustain = 0
	var turn90_time := -1.0
	for frame in records["turn90"]:
		if abs(wrapf(frame["facing"] - (-PI / 2.0), -PI, PI)) < deg_to_rad(10.0):
			turn90_time = frame["t"]
			break
	var turn180_time := -1.0
	for frame in records["turn180"]:
		if abs(wrapf(frame["facing"] - PI, -PI, PI)) < deg_to_rad(10.0):
			turn180_time = frame["t"]
			break
	var course_max_x := -1e9
	var course_max_y := 0.0
	for frame in records["course"]:
		course_max_x = maxf(course_max_x, frame["pos"].x)
		course_max_y = maxf(course_max_y, frame["pos"].y)
	var dwell: Array = _character.dwell_times().duplicate()
	var search_avg_ms := 0.0
	var search_amortized_ms := 0.0
	if _character.search_count > 0:
		search_avg_ms = _character.search_total_usec / 1000.0 / _character.search_count
	if _character.physics_frames > 0:
		search_amortized_ms = _character.search_total_usec / 1000.0 / _character.physics_frames
	var result := {
		"mode": mode,
		"h0": h0,
		"walk_target_speed": WALK_SPEED,
		"walk_actual_speed": _actual_speed(records["walk"]),
		"run_target_speed": RUN_SPEED,
		"run_actual_speed": _actual_speed(records["run"]),
		"walk_foot_slip": _foot_slip(records["walk"], h0, WALK_SPEED),
		"run_foot_slip": _foot_slip(records["run"], h0, RUN_SPEED),
		"walk_response_t50": _response_time(records["walk"], WALK_SPEED * 0.5),
		"walk_response_t90": _response_time(records["walk"], WALK_SPEED * 0.9),
		"run_response_t50": _response_time(records["run"], RUN_SPEED * 0.5),
		"run_response_t90": _response_time(records["run"], RUN_SPEED * 0.9),
		"stop_time": stop_time,
		"stop_distance": stop_distance,
		"turn90_time": turn90_time,
		"turn180_time": turn180_time,
		"backward_distance": _segment_distance(records["backward"]),
		"side_distance": _segment_distance(records["side"]),
		"course_reached": course_max_x >= 18.0,
		"course_max_x": course_max_x,
		"course_max_y": course_max_y,
		"switch_count": _character.switch_events.size(),
		"switches_per_second": _character.switch_events.size() / total_time,
		"dwell_median": _median(dwell),
		"search_count": _character.search_count,
		"search_avg_ms": search_avg_ms,
		"search_max_ms": _character.search_max_usec / 1000.0,
		"search_amortized_ms_per_frame": search_amortized_ms,
		"pose_jump_p99": _percentile(_character.pose_jump_samples, 0.99),
		"pose_normal_p99": _percentile(_character.pose_normal_samples, 0.99),
		"root_jump_p99": _percentile(_character.root_jump_samples, 0.99),
		"root_jump_max": _percentile(_character.root_jump_samples, 1.0),
		"yaw_jump_p99_deg": rad_to_deg(_percentile(_character.yaw_jump_samples, 0.99)),
		"candidate_count": _character.candidate_count(),
		"request_timeouts": _character.request_timeouts,
	}
	if mode != "mm":
		result["daily"] = _daily_metrics(records)
	return result


func _daily_metrics(records: Dictionary) -> Dictionary:
	var hand_errors: Array = []
	for frame in records["push"]:
		if frame["t"] < 1.0:
			continue
		var crate: Vector3 = frame["crate"]
		var cyaw: float = frame["crate_yaw"]
		var forward := Vector3(-sin(cyaw), 0, -cos(cyaw))
		var right := Vector3(cos(cyaw), 0, -sin(cyaw))
		for i in 2:
			var side := -0.22 if i == 0 else 0.22
			var target := crate - forward * 0.30 + right * side + Vector3(0, 0.45, 0)
			var wrist: Vector3 = frame["wrist_l"] if i == 0 else frame["wrist_r"]
			hand_errors.append(wrist.distance_to(target))
	var seated_pelvis: Array = []
	for frame in records["seated"]:
		seated_pelvis.append(frame["pelvis"].y)
	var transitions: Array = []
	var max_root_jump := 0.0
	var max_yaw_jump := 0.0
	for event in _character.transition_events:
		transitions.append(event)
		max_root_jump = maxf(max_root_jump, float(event["root_jump"]))
		max_yaw_jump = maxf(max_yaw_jump, float(event["yaw_jump_deg"]))
	var crate_start: Vector3 = records["push"][0]["crate"]
	var crate_end: Vector3 = records["push"][records["push"].size() - 1]["crate"]
	return {
		"crouch_walk_distance": _segment_distance(records["crouch_walk"]),
		"seated_pelvis_height_median": _median(seated_pelvis),
		"push_distance": _segment_distance(records["push"]),
		"crate_distance": Vector2(crate_end.x - crate_start.x,
				crate_end.z - crate_start.z).length(),
		"hand_error_median": _median(hand_errors),
		"hand_error_p90": _percentile(hand_errors, 0.9),
		"carry_walk_distance": _segment_distance(records["carry_walk"]),
		"final_posture": records["daily_end"][records["daily_end"].size() - 1]["posture"],
		"transition_max_root_jump": max_root_jump,
		"transition_max_yaw_jump_deg": max_yaw_jump,
		"transitions": transitions,
		"action_log": _character.action_log.duplicate(),
	}


func _run_replay() -> void:
	var modes: Array = ["hybrid", "mm", "state"]
	if _args.has("only"):
		modes = [_args["only"]]
	var results := {}
	for mode in modes:
		results[mode] = _run_mode_replay(mode)
	var summary := {
		"implementation": "godot-mm-hybrid",
		"conditions": {
			"input_replay_fps": 60,
			"walk_target_speed": WALK_SPEED,
			"run_target_speed": RUN_SPEED,
			"search_interval_frames": 6,
			"candidate_stride": 2,
			"traj_weight": _character.traj_weight,
			"foot_pos_weight": _character.foot_pos_weight,
			"continuation_bonus": _character.continuation_bonus,
			"search_threads": _character.search_threads,
			"foot_ik": _character.foot_ik_enabled,
			"jump": "該当なし（移動専用データベース）",
		},
		"modes": results,
	}
	print("EVAL_SUMMARY " + JSON.stringify(summary))
	get_tree().quit()


# --- 撮影 ---

func _preview_segments() -> Array:
	var north := Vector3(0, 0, -1)
	var east := Vector3(1, 0, 0)
	return [
		{"name": "idle", "duration": 2.0, "vel": Vector3.ZERO, "label": "待機"},
		{"name": "walk", "duration": 4.0, "vel": north * WALK_SPEED, "label": "歩行"},
		{"name": "run", "duration": 3.0, "vel": north * RUN_SPEED, "label": "走行"},
		{"name": "stop", "duration": 3.0, "vel": Vector3.ZERO, "label": "停止"},
		{"name": "turn", "duration": 4.0, "vel": east * WALK_SPEED, "label": "方向転換"},
		{"name": "course", "duration": 14.0, "vel": east * WALK_SPEED,
			"reset": Vector3(2, 0, -6), "yaw": -PI / 2.0, "label": "坂・階段"},
		{"name": "end", "duration": 2.0, "vel": Vector3.ZERO, "label": "停止"},
	]


func _run_preview() -> void:
	_preview_gallery = _args.has("gallery")
	_preview_camera = _args.get("camera", "diag" if _preview_gallery else "side")
	_preview_capture = _args.get("capture", "")
	_script = _daily_script() if _preview_gallery else _preview_segments()
	_script_index = 0
	_script_step = 0
	_preview_frame = 1
	_label.visible = _preview_gallery
	_character.mode = "hybrid"
	if _preview_gallery:
		_character.reset_character(Vector3(0, 0, 8), 0.0)
	else:
		_character.reset_character(Vector3(0, 0, 10), 0.0)
	_start_script_segment()


func _start_script_segment() -> void:
	if _script_index >= _script.size():
		return
	var segment: Dictionary = _script[_script_index]
	if segment.has("reset") and _preview_gallery:
		_character.reset_character(segment["reset"], segment.get("yaw", 0.0))
	elif segment.has("reset") and segment["name"] == "course":
		_character.reset_character(segment["reset"], segment.get("yaw", 0.0))
	_apply_script_action(segment)
	_character.set_input(segment["vel"], segment.get("facing", 0.0), segment.has("facing"))
	_label.text = segment.get("label", "")


func _preview_physics() -> void:
	if _script_index >= _script.size():
		get_tree().quit()
		return
	_step_character()
	_update_preview_camera(_preview_camera)
	if _preview_capture != "":
		RenderingServer.force_draw(false)
		var image := _viewport.get_texture().get_image()
		image.save_jpg(_preview_capture.path_join("frame%08d.jpg" % _preview_frame), 0.85)
	_preview_frame += 1
	_script_step += 1
	var segment: Dictionary = _script[_script_index]
	if _script_step >= int(round(segment["duration"] / DT)):
		_script_index += 1
		_script_step = 0
		if _script_index < _script.size():
			_start_script_segment()
		else:
			get_tree().quit()


func _update_preview_camera(camera_name: String) -> void:
	var target: Vector3 = _character.position + Vector3(0, 1.1, 0)
	var offset := Vector3(5.5, 0.5, 0)
	if camera_name == "front":
		offset = Vector3(0, 0.5, -5.5)
	elif camera_name == "diag":
		offset = Vector3(3.9, 1.3, 3.9)
	_camera.current = true
	_camera.position = target + offset * PREVIEW_CAMERA_SCALE
	_camera.look_at(target, Vector3.UP)
