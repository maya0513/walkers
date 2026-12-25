extends Node
## 評価コース兼デモ。入力再生、代表カット撮影、自由操作を持つ。
## 描画はSubViewport内で行い、撮影時は強制描画でフレームを取り出すため、
## 画面ロック中でも撮れる。

const CharacterScript := preload("res://character/character.gd")
const WALK_SPEED := 1.05
const RUN_SPEED := 4.2
const DT := 1.0 / 60.0
# 録画カメラは評価規約のオフセット全体にこの係数を掛けて寄せる局所逸脱。
# FOV 50・対象点（体+1.1m）・方向と仰角は規約どおりで、距離だけが0.65倍になる。
const PREVIEW_CAMERA_SCALE := 0.65

var _viewport: SubViewport
var _world: Node3D
var _camera: Camera3D
var _character: Node3D
var _hud: Label
var _args := {}
var _demo_camera_yaw := 0.0
var _demo_camera_pitch := 0.35
var _preview_segment := 0
var _preview_step := 0
var _preview_frame := 1
var _preview_camera := "side"
var _preview_capture := ""
var _preview_logged_gates := {}


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--") and arg.contains("="):
			var parts := arg.trim_prefix("--").split("=", false, 1)
			_args[parts[0]] = parts[1]
		elif arg.begins_with("--"):
			_args[arg.trim_prefix("--")] = "true"
	_build_scene()
	_character.mode = _args.get("mode", "mm")
	if _args.has("traj-weight"):
		_character.traj_weight = float(_args["traj-weight"])
	if _args.has("foot-weight"):
		_character.foot_pos_weight = float(_args["foot-weight"])
	if _args.has("bonus"):
		_character.continuation_bonus = float(_args["bonus"])
	if _args.has("inertial-tau"):
		_character.inertial_tau = float(_args["inertial-tau"])
	if _args.has("root-tau"):
		_character.root_inertial_tau = float(_args["root-tau"])
	if _args.has("threads"):
		_character.search_threads = int(_args["threads"])
	_character.setup()
	if _args.has("replay"):
		_run_replay()
	elif _args.has("preview"):
		_run_preview()
	else:
		_hud.visible = true
		_character.reset_character(Vector3(0, 0, 10), 0.0)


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


func _box(pos: Vector3, size: Vector3, color: Color, rot_z := 0.0) -> void:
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
	_world.add_child(instance)


func _build_course() -> void:
	_box(Vector3(0, -0.05, 0), Vector3(90, 0.1, 90), Color(0.42, 0.46, 0.42))
	for i in range(-20, 21, 2):
		_box(Vector3(i, 0.002, 0), Vector3(0.03, 0.004, 44), Color(0.36, 0.4, 0.36))
		_box(Vector3(0, 0.002, i), Vector3(44, 0.004, 0.03), Color(0.36, 0.4, 0.36))
	# 坂 x=8..12（高さ0.8）、台 x=12..14、階段 x=14..17.2（8段）
	var slope_length := sqrt(4.0 * 4.0 + 0.8 * 0.8)
	_box(Vector3(10, 0.36, -6), Vector3(slope_length, 0.1, 6),
		Color(0.55, 0.5, 0.45), atan2(0.8, 4.0))
	_box(Vector3(13, 0.4, -6), Vector3(2, 0.8, 6), Color(0.55, 0.5, 0.45))
	for step in 8:
		var height := 0.8 - 0.1 * (step + 1)
		_box(Vector3(14.2 + 0.4 * step, height * 0.5, -6),
			Vector3(0.4, height, 6), Color(0.6, 0.55, 0.5))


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


func _step_character() -> void:
	_character.update_character(DT)
	_character.position.y = terrain_height(_character.position.x, _character.position.z)
	_character.refresh_fk()


func _physics_process(_delta: float) -> void:
	if _args.has("preview"):
		_preview_physics()
		return
	if _args.has("replay"):
		return
	if Input.is_key_pressed(KEY_Q):
		_demo_camera_yaw += 1.6 * DT
	if Input.is_key_pressed(KEY_E):
		_demo_camera_yaw -= 1.6 * DT
	if Input.is_key_pressed(KEY_PAGEUP):
		_demo_camera_pitch = clampf(_demo_camera_pitch + 1.2 * DT, 0.05, 1.2)
	if Input.is_key_pressed(KEY_PAGEDOWN):
		_demo_camera_pitch = clampf(_demo_camera_pitch - 1.2 * DT, 0.05, 1.2)
	if Input.is_physical_key_pressed(KEY_TAB) and not _tab_was_pressed:
		_character.mode = "baseline" if _character.mode == "mm" else "mm"
		_character.reset_character(_character.position, _character.facing_yaw)
	_tab_was_pressed = Input.is_physical_key_pressed(KEY_TAB)
	if Input.is_key_pressed(KEY_R):
		_character.reset_character(Vector3(0, 0, 10), 0.0)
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
	_hud.text = "mode: %s  WASD move / Shift run / Tab mode / Q E camera / R reset\nMotion data: Open Motion Project by ACCAD/The Ohio State University, CC BY 3.0" % _character.mode


var _tab_was_pressed := false


func _segments() -> Array:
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


func _run_mode_replay(mode: String) -> Dictionary:
	_character.mode = mode
	_character.switch_events.clear()
	_character.search_count = 0
	_character.search_total_usec = 0
	_character.search_max_usec = 0
	_character.physics_frames = 0
	_character.pose_jump_samples.clear()
	_character.pose_normal_samples.clear()
	_character.root_jump_samples.clear()
	_character.yaw_jump_samples.clear()
	_character._dwell_times.clear()
	var records := {}
	var total_time := 0.0
	for segment in _segments():
		if segment.has("reset"):
			_character.reset_character(segment["reset"], segment.get("yaw", 0.0))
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
			})
		records[segment["name"]] = frames
		if _args.has("debug"):
			print("SEG ", segment["name"], " pos=", _character.position,
				" facing_deg=", rad_to_deg(_character.facing_yaw),
				" speed=", Vector2(_character.velocity.x, _character.velocity.z).length(),
				" clip=", _character.current_clip_name(),
				" frame=", _character.current_frame(),
				" switches=", _character.switch_events.size())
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
				samples.append(Vector2(ankle.x - prev.x, ankle.z - prev.z).length() / DT)
	if samples.size() < 100:
		return {"status": "計測不能（サンプル不足）", "samples": samples.size()}
	return {
		"median": _median(samples),
		"p90": _percentile(samples, 0.9),
		"samples": samples.size(),
	}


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


func _compute_metrics(mode: String, records: Dictionary, total_time: float) -> Dictionary:
	var idle_frames: Array = records["idle"]
	var ankle_heights: Array = []
	for frame in idle_frames:
		if frame["t"] > 0.5:
			ankle_heights.append(frame["ankle_l"].y)
			ankle_heights.append(frame["ankle_r"].y)
	var h0 := _median(ankle_heights)
	var walk_frames: Array = records["walk"]
	var run_frames: Array = records["run"]
	var stop_frames: Array = records["stop"]
	var stop_time := -1.0
	var stop_distance := 0.0
	var sustain := 0
	var path := 0.0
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
	var course_frames: Array = records["course"]
	var course_max_x := -1e9
	var course_max_y := 0.0
	for frame in course_frames:
		course_max_x = maxf(course_max_x, frame["pos"].x)
		course_max_y = maxf(course_max_y, frame["pos"].y)
	var dwell: Array = _character.dwell_times().duplicate()
	var search_avg_ms := 0.0
	var search_amortized_ms := 0.0
	if _character.search_count > 0:
		search_avg_ms = _character.search_total_usec / 1000.0 / _character.search_count
	if _character.physics_frames > 0:
		search_amortized_ms = _character.search_total_usec / 1000.0 / _character.physics_frames
	return {
		"mode": mode,
		"h0": h0,
		"walk_target_speed": WALK_SPEED,
		"walk_actual_speed": _actual_speed(walk_frames),
		"run_target_speed": RUN_SPEED,
		"run_actual_speed": _actual_speed(run_frames),
		"walk_foot_slip": _foot_slip(walk_frames, h0, WALK_SPEED),
		"run_foot_slip": _foot_slip(run_frames, h0, RUN_SPEED),
		"walk_response_t50": _response_time(walk_frames, WALK_SPEED * 0.5),
		"walk_response_t90": _response_time(walk_frames, WALK_SPEED * 0.9),
		"run_response_t50": _response_time(run_frames, RUN_SPEED * 0.5),
		"run_response_t90": _response_time(run_frames, RUN_SPEED * 0.9),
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
	}


func _segment_distance(frames: Array) -> float:
	var start: Vector3 = frames[0]["pos"]
	var end: Vector3 = frames[frames.size() - 1]["pos"]
	return Vector2(end.x - start.x, end.z - start.z).length()


func _run_replay() -> void:
	var modes: Array = ["mm", "baseline"]
	if _args.has("only"):
		modes = [_args["only"]]
	var results := {}
	for mode in modes:
		results[mode] = _run_mode_replay(mode)
	var summary := {
		"implementation": "godot-motion-matching",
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
			"jump": "該当なし（移動専用データベース）",
			"crouch": "該当なし（移動専用データベース）",
		},
		"modes": results,
	}
	if results.has("mm") and results.has("baseline"):
		summary["comparison"] = _compare(results["mm"], results["baseline"])
	print("EVAL_SUMMARY " + JSON.stringify(summary))
	get_tree().quit()


func _compare(mm: Dictionary, baseline: Dictionary) -> Dictionary:
	var gates := {}
	var mm_slip: Dictionary = mm["walk_foot_slip"]
	var base_slip: Dictionary = baseline["walk_foot_slip"]
	if mm_slip.has("median") and base_slip.has("median"):
		gates["walk_foot_slip_median"] = mm_slip["median"] <= base_slip["median"] \
			and mm_slip["median"] <= 0.10
		gates["walk_foot_slip_p90"] = mm_slip["p90"] <= base_slip["p90"] * 1.1
	else:
		gates["walk_foot_slip_median"] = false
		gates["walk_foot_slip_p90"] = false
	gates["walk_response_t90"] = mm["walk_response_t90"] > 0.0 \
		and mm["walk_response_t90"] <= baseline["walk_response_t90"] * 1.2
	gates["run_response_t90"] = mm["run_response_t90"] > 0.0 \
		and mm["run_response_t90"] <= baseline["run_response_t90"] * 1.2
	gates["stop_time"] = mm["stop_time"] > 0.0 \
		and mm["stop_time"] <= baseline["stop_time"] * 1.2
	gates["turn90_time"] = mm["turn90_time"] > 0.0 \
		and mm["turn90_time"] <= baseline["turn90_time"] + 0.2
	gates["turn180_time"] = mm["turn180_time"] > 0.0 \
		and mm["turn180_time"] <= baseline["turn180_time"] + 0.2
	gates["switches_per_second"] = mm["switches_per_second"] <= 2.0
	gates["dwell_median"] = mm["dwell_median"] >= 0.3
	gates["search_amortized_ms_per_frame"] = mm["search_amortized_ms_per_frame"] < 1.0
	gates["pose_jump_ratio"] = mm["pose_normal_p99"] > 0.0 \
		and mm["pose_jump_p99"] <= mm["pose_normal_p99"] * 1.5
	gates["root_jump_p99"] = mm["root_jump_p99"] < 0.02
	gates["yaw_jump_p99_deg"] = mm["yaw_jump_p99_deg"] < 3.0
	return gates


func _preview_segments() -> Array:
	var north := Vector3(0, 0, -1)
	var east := Vector3(1, 0, 0)
	return [
		{"name": "待機", "duration": 2.0, "vel": Vector3.ZERO},
		{"name": "歩行（北）", "duration": 4.0, "vel": north * WALK_SPEED},
		{"name": "走行（北）", "duration": 3.0, "vel": north * RUN_SPEED},
		{"name": "停止", "duration": 3.0, "vel": Vector3.ZERO},
		{"name": "東への歩行（坂→台→階段）", "duration": 16.0,
			"vel": east * WALK_SPEED},
		{"name": "停止", "duration": 2.0, "vel": Vector3.ZERO},
	]


# 区間開始時刻を標準出力へ1行出す。録画内HUDには出さない。
func _log_preview_event(event_name: String) -> void:
	var pos: Vector3 = _character.position
	print("PREVIEW_SEGMENT name=%s frame=%d t=%.2f pos=(%.2f, %.2f, %.2f)" % [
		event_name, _preview_frame, (_preview_frame - 1) * DT,
		pos.x, pos.y, pos.z])


func _run_preview() -> void:
	_preview_camera = _args.get("camera", "side")
	_preview_capture = _args.get("capture", "")
	_preview_segment = 0
	_preview_step = 0
	_preview_frame = 1
	_character.reset_character(Vector3(0, 0, 10), 0.0)
	_character.set_input(_preview_segments()[0]["vel"], 0.0, false)
	_log_preview_event(_preview_segments()[0]["name"])


# 東への歩行区間内の坂・台・階段の開始を、地形判定の閾値を跨いだ
# 最初のフレームで記録する。
func _log_preview_gates() -> void:
	var pos: Vector3 = _character.position
	if pos.z < -9.0 or pos.z > -3.0:
		return
	for gate in [["坂", 8.0], ["台", 12.0], ["階段", 14.0], ["階段終わり", 17.2]]:
		if pos.x >= gate[1] and not _preview_logged_gates.has(gate[0]):
			_preview_logged_gates[gate[0]] = true
			_log_preview_event(gate[0])


func _preview_physics() -> void:
	var segments := _preview_segments()
	if _preview_segment >= segments.size():
		get_tree().quit()
		return
	_step_character()
	_log_preview_gates()
	_update_preview_camera(_preview_camera)
	if _preview_capture != "":
		RenderingServer.force_draw(false)
		var image := _viewport.get_texture().get_image()
		image.save_jpg(_preview_capture.path_join("frame%08d.jpg" % _preview_frame), 0.85)
	_preview_frame += 1
	_preview_step += 1
	var segment: Dictionary = segments[_preview_segment]
	if _preview_step >= int(round(segment["duration"] / DT)):
		_preview_segment += 1
		_preview_step = 0
		if _preview_segment < segments.size():
			_character.set_input(segments[_preview_segment]["vel"], 0.0, false)
			_log_preview_event(segments[_preview_segment]["name"])
		else:
			_log_preview_event("終了")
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
