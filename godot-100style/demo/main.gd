extends Node3D
## 評価コース兼デモ。地形生成、プレイヤー入力、カメラ、
## 入力再生（--replay）、代表カット用シナリオ（--preview、
## --camera=front|side|diag）、動作ギャラリー録画（--gallery）と、
## docs/evaluation.mdの共通定義による
## 計測を持つ。キャラクター本体は input_direction と
## target_speed だけを受け取る。

const CharacterScene := preload("res://character/character.tscn")
const GalleryScript := preload("res://demo/gallery.gd")
const WALK := 0.912
const JOG := 1.779

var _character: CharacterBody3D
var _camera: Camera3D
var _label: Label
var _skeleton: Skeleton3D
var _foot_left := -1
var _foot_right := -1

var _replay := false
var _preview := false
var _record := false
var _gallery := false
var _preview_camera := "side"
var _capture_dir := ""
var _capture_index := 0
var _capture_stride := 1
var _capture_frame := 0
var _capture_started := false
var _world: Node
var _viewport: SubViewport
var _segments: Array[Dictionary] = []
var _segment_index := -1
var _segment_frame := 0
var _frame := 0
var _heading := Vector3(0, 0, -1)
var _cam_mode := "side"

var _cam_yaw := 0.0
var _cam_pitch := -0.35
var _cam_distance := 5.0
var _dragging := false

# 計測（docs/evaluation.mdの共通定義）
var _eval := {}
var _h0_samples: Array[float] = []
var _h0 := -1.0
var _slip_samples: Array[float] = []
var _prev_feet: Array[Vector3] = []
var _seg_start_pos := Vector3.ZERO
var _steady_start_pos := Vector3.ZERO
var _delay50 := -1
var _delay90 := -1
var _stop_start_pos := Vector3.ZERO
var _stop_still_frames := 0
var _stop_done_frame := -1
var _stop_done_pos := Vector3.ZERO
var _turn_done_frame := -1
var _csv: FileAccess


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg == "--gallery" or arg.begins_with("--capture="):
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			Engine.max_fps = 0
			break
	_replay = "--replay" in args or "--preview" in args
	_preview = "--preview" in args
	_record = "--record" in args
	_gallery = "--gallery" in args
	if _gallery:
		var gallery := Node3D.new()
		gallery.set_script(GalleryScript)
		add_child(gallery)
		return
	for arg in args:
		if arg.begins_with("--camera="):
			_preview_camera = arg.trim_prefix("--camera=")
		elif arg.begins_with("--capture="):
			_capture_dir = arg.trim_prefix("--capture=")
		elif arg.begins_with("--capture-stride="):
			_capture_stride = maxi(1, int(arg.trim_prefix("--capture-stride=")))
	_world = self
	if _capture_dir != "":
		# 画面ロック中の提示間引きを避けるため、撮影はSubViewportの
		# 強制描画で行う（ギャラリーと同じ方式）。
		_viewport = SubViewport.new()
		_viewport.size = Vector2i(960, 540)
		_viewport.own_world_3d = true
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		var container := SubViewportContainer.new()
		container.set_anchors_preset(Control.PRESET_FULL_RECT)
		container.stretch = true
		add_child(container)
		container.add_child(_viewport)
		_world = _viewport
	_build_course()
	_character = CharacterScene.instantiate()
	_world.add_child(_character)
	_character.global_position = Vector3(0, 0.1, 6)
	_skeleton = _character.get_node("Visual/gray_humanoid/Humanoid/Skeleton3D")
	_foot_left = _skeleton.find_bone("LeftFoot")
	_foot_right = _skeleton.find_bone("RightFoot")
	_camera = Camera3D.new()
	_camera.fov = 50.0
	_world.add_child(_camera)
	if _viewport:
		_camera.current = true
	var layer := CanvasLayer.new()
	_world.add_child(layer)
	_label = Label.new()
	_label.position = Vector2(16, 12)
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_label.add_theme_constant_override("shadow_offset_x", 1)
	_label.add_theme_constant_override("shadow_offset_y", 1)
	layer.add_child(_label)
	_label.visible = not _preview
	if _replay:
		_segments = _make_preview_segments() if _preview else _make_segments()
		if _record:
			DirAccess.make_dir_recursive_absolute("res://demo/output")
			_csv = FileAccess.open("res://demo/output/replay.csv", FileAccess.WRITE)
			_csv.store_line("frame,segment,pos_x,pos_y,pos_z,speed,yaw_deg,foot_l_y,foot_r_y")
		_next_segment()


func _process(_delta: float) -> void:
	if _capture_dir != "" and not _capture_started:
		_capture_started = true
		_run_capture()


func _run_capture() -> void:
	# 画面ロック中の提示間引きで--write-movieが凍結するため、
	# 物理とアニメーションを固定60fpsで手動で進め、強制描画で撮る。
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	set_physics_process(false)
	_character.set_physics_process(false)
	var tree: AnimationTree = null
	for child in _character.get_children():
		if child is AnimationTree:
			tree = child
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	DirAccess.make_dir_recursive_absolute(_capture_dir)
	while _segment_index < _segments.size():
		_frame += 1
		_replay_step()
		if _segment_index >= _segments.size():
			break
		_character._physics_process(1.0 / 60.0)
		tree.advance(1.0 / 60.0)
		_update_camera()
		if _capture_frame % _capture_stride == 0:
			_skeleton.force_update_all_bone_transforms()
			RenderingServer.force_draw(false)
			await RenderingServer.frame_post_draw
			var image := _viewport.get_texture().get_image()
			image.save_png(_capture_dir.path_join("frame%08d.png" % _capture_index))
			_capture_index += 1
		_capture_frame += 1
	print("CAPTURE_DONE frames=", _capture_index)
	get_tree().quit()


func _physics_process(_delta: float) -> void:
	if _gallery or _capture_dir != "":
		return
	_frame += 1
	if _replay:
		_replay_step()
	else:
		_player_step()
	_update_camera()
	_update_label()
	if _replay:
		_sample_metrics()


# --- 入力再生 ---

func _make_segments() -> Array[Dictionary]:
	var fwd := Vector3(0, 0, -1)
	var back := Vector3(0, 0, 1)
	var right := Vector3(1, 0, 0)
	var left := Vector3(-1, 0, 0)
	var none := Vector3.ZERO
	return [
		{"name": "idle", "key": "idle", "frames": 120, "pos": Vector3(0, 0.1, 6), "dir": none, "speed": 0.0, "cam": "side"},
		{"name": "walk", "key": "walk", "frames": 360, "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "jog", "key": "run", "frames": 360, "dir": fwd, "speed": JOG, "cam": "side"},
		{"name": "stop", "key": "stop", "frames": 150, "dir": none, "speed": 0.0, "cam": "side"},
		{"name": "idle_short", "frames": 18, "pos": Vector3(0, 0.1, 6), "dir": none, "speed": 0.0, "cam": "side"},
		{"name": "walk_start_a", "frames": 180, "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "idle_long", "frames": 102, "pos": Vector3(0, 0.1, 6), "dir": none, "speed": 0.0, "cam": "side"},
		{"name": "walk_start_b", "frames": 180, "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "turn90_a", "frames": 150, "pos": Vector3(10, 0.1, 4), "dir": fwd, "speed": WALK, "cam": "diag"},
		{"name": "turn90_b", "key": "turn90", "frames": 180, "dir": right, "speed": WALK, "cam": "diag"},
		{"name": "turn180", "key": "turn180", "frames": 240, "dir": left, "speed": WALK, "cam": "diag"},
		{"name": "slope_up", "frames": 420, "pos": Vector3(-10, 0.1, 6), "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "slope_down", "frames": 420, "dir": back, "speed": WALK, "cam": "side"},
		{"name": "stairs_up", "frames": 300, "pos": Vector3(-18, 0.1, 3.5), "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "stairs_down", "frames": 300, "dir": back, "speed": WALK, "cam": "side"},
		{"name": "drop", "frames": 240, "pos": Vector3(18, 1.1, 5), "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "idle_end", "frames": 90, "dir": none, "speed": 0.0, "cam": "side"},
	]


func _make_preview_segments() -> Array[Dictionary]:
	# 代表カット用。待機、歩行、走行、停止、90度方向転換、坂、階段。
	var fwd := Vector3(0, 0, -1)
	var right := Vector3(1, 0, 0)
	var none := Vector3.ZERO
	return [
		{"name": "idle", "frames": 60, "pos": Vector3(0, 0.1, 6), "dir": none, "speed": 0.0, "cam": "side"},
		{"name": "walk", "frames": 180, "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "jog", "frames": 180, "dir": fwd, "speed": JOG, "cam": "side"},
		{"name": "stop", "frames": 90, "dir": none, "speed": 0.0, "cam": "side"},
		{"name": "turn_fwd", "frames": 90, "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "turn90", "frames": 150, "dir": right, "speed": WALK, "cam": "side"},
		{"name": "slope_up", "frames": 180, "pos": Vector3(-10, 0.1, 4), "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "stairs_up", "frames": 180, "pos": Vector3(-18, 0.1, 3.5), "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "idle_end", "frames": 60, "dir": none, "speed": 0.0, "cam": "side"},
	]


func _next_segment() -> void:
	if _segment_index >= 0:
		_report_segment(_segments[_segment_index])
	_segment_index += 1
	_segment_frame = 0
	_slip_samples.clear()
	_prev_feet.clear()
	_delay50 = -1
	_delay90 = -1
	_stop_still_frames = 0
	_stop_done_frame = -1
	_turn_done_frame = -1
	if _segment_index >= _segments.size():
		if not _preview:
			_eval["implementation"] = "godot-100style"
			print("EVAL_SUMMARY ", JSON.stringify(_eval))
		print("REPLAY_DONE frames=", _frame)
		if _csv:
			_csv.close()
		get_tree().quit()
		return
	var seg := _segments[_segment_index]
	if seg.has("pos"):
		_character.global_position = seg["pos"]
		_character.velocity = Vector3.ZERO
		_character.rotation.y = atan2(_heading.x, _heading.z)
	_seg_start_pos = _character.global_position
	_stop_start_pos = _character.global_position
	_cam_mode = seg["cam"]


func _replay_step() -> void:
	var seg := _segments[_segment_index]
	var dir: Vector3 = seg["dir"]
	if dir.length() > 0.01:
		_heading = dir
	_character.input_direction = dir
	_character.target_speed = seg["speed"]
	_segment_frame += 1
	if _segment_frame >= int(seg["frames"]):
		_next_segment()


# --- プレイヤー操作 ---

func _player_step() -> void:
	var input := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		input.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		input.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		input.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		input.x += 1.0
	var basis_yaw := Basis(Vector3.UP, _cam_yaw)
	var dir := basis_yaw * Vector3(input.x, 0, input.y)
	if dir.length() > 0.01:
		dir = dir.normalized()
		_heading = dir
	_character.input_direction = dir
	var jog := Input.is_key_pressed(KEY_SHIFT)
	_character.target_speed = JOG if jog else WALK
	if input == Vector2.ZERO:
		_character.target_speed = 0.0
	for i in 5:
		if Input.is_key_pressed(KEY_1 + i):
			var spots := [Vector3(0, 0.1, 6), Vector3(10, 0.1, 4), Vector3(-10, 0.1, 6),
					Vector3(-18, 0.1, 3.5), Vector3(18, 1.1, 5)]
			_character.global_position = spots[i]
			_character.velocity = Vector3.ZERO


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = mb.pressed
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			_cam_distance = clampf(_cam_distance - 0.5, 2.0, 12.0)
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			_cam_distance = clampf(_cam_distance + 0.5, 2.0, 12.0)
	elif event is InputEventMouseMotion and _dragging:
		var mm := event as InputEventMouseMotion
		_cam_yaw -= mm.relative.x * 0.005
		_cam_pitch = clampf(_cam_pitch - mm.relative.y * 0.005, -1.2, 0.2)


# --- カメラと表示 ---

func _update_camera() -> void:
	var target := _character.global_position + Vector3(0, 1.1, 0)
	if _preview:
		# docs/evaluation.mdの共通カメラ方向・FOV・注視点を保ち、
		# 視認性のためオフセットだけ規約値の0.7倍にする（局所逸脱）。
		# 平滑化なしの剛体追従。
		var offset := Vector3(3.85, 0.35, 0)
		if _preview_camera == "front":
			offset = Vector3(0, 0.35, -3.85)
		elif _preview_camera == "diag":
			offset = Vector3(2.73, 0.91, 2.73)
		_camera.global_position = target + offset
		_camera.look_at(target)
	elif _replay:
		# 平滑化なしの剛体追従。加速遅延や足滑りをカメラで隠さない。
		var right := _heading.cross(Vector3.UP).normalized()
		var offset: Vector3
		if _cam_mode == "diag":
			offset = -_heading * 4.0 + right * 2.5 + Vector3(0, 2.0, 0)
		else:
			offset = right * 4.5 + Vector3(0, 1.4, 0)
		_camera.global_position = target + offset
		_camera.look_at(target)
	else:
		var offset := Basis(Vector3.UP, _cam_yaw) * Basis(Vector3.RIGHT, _cam_pitch) \
				* Vector3(0, 0, _cam_distance)
		_camera.global_position = target + offset
		_camera.look_at(target)


func _update_label() -> void:
	var speed: float = _character.horizontal_speed()
	if _replay and _segment_index < _segments.size():
		_label.text = "%s  %.2f m/s  %s" % [_segments[_segment_index]["name"], speed,
				"接地" if _character.is_on_floor() else "空中"]
	else:
		_label.text = "WASD 移動 / Shift 走行 / 右ドラッグ 視点 / 1-5 移動  %.2f m/s" % speed


# --- 計測（補助） ---

func _foot_pos(bone: int) -> Vector3:
	return _skeleton.global_transform * _skeleton.get_bone_global_pose(bone).origin


func _sample_metrics() -> void:
	var feet: Array[Vector3] = [_foot_pos(_foot_left), _foot_pos(_foot_right)]
	var speed: float = _character.horizontal_speed()
	var seg := _segments[_segment_index] if _segment_index < _segments.size() else {}
	var key: String = seg.get("key", "")
	var target: float = seg.get("speed", 0.0)
	if key == "idle" and _segment_frame > 30:
		_h0_samples.append(feet[0].y)
		_h0_samples.append(feet[1].y)
	if key in ["walk", "run"]:
		if _segment_frame <= 1 and speed >= target * 0.5:
			_delay50 = -2 # 開始時点で到達済み。応答として測らない
		if _delay50 == -1 and speed >= target * 0.5:
			_delay50 = _segment_frame
		if _delay90 < 0 and speed >= target * 0.9:
			_delay90 = _segment_frame
		if _segment_frame == 60:
			_steady_start_pos = _character.global_position
		if _segment_frame > 60 and _h0 >= 0.0 and _character.is_on_floor() \
				and absf(speed - target) <= target * 0.05 \
				and _prev_feet.size() == 2:
			for i in 2:
				var v: Vector3 = (feet[i] - _prev_feet[i]) * 60.0
				if feet[i].y <= _h0 + 0.03:
					_slip_samples.append(Vector2(v.x, v.z).length())
	if key == "stop" and _stop_done_frame < 0:
		if speed < 0.05:
			_stop_still_frames += 1
			if _stop_still_frames >= 15:
				_stop_done_frame = _segment_frame - 14
				_stop_done_pos = _character.global_position
		else:
			_stop_still_frames = 0
	if key in ["turn90", "turn180"] and _turn_done_frame < 0:
		var forward := _character.global_transform.basis.z
		forward.y = 0.0
		var dir: Vector3 = seg["dir"]
		if forward.normalized().angle_to(dir) < deg_to_rad(10.0):
			_turn_done_frame = _segment_frame
	_prev_feet = feet
	if _csv and not seg.is_empty():
		_csv.store_line("%d,%s,%.3f,%.3f,%.3f,%.3f,%.1f,%.3f,%.3f" % [_frame, seg["name"],
				_character.global_position.x, _character.global_position.y,
				_character.global_position.z, speed,
				rad_to_deg(_character.rotation.y), feet[0].y, feet[1].y])


func _median(values: Array[float]) -> float:
	if values.is_empty():
		return -1.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


func _report_segment(seg: Dictionary) -> void:
	var dist := _character.global_position.distance_to(_seg_start_pos)
	print("SEGMENT %s frames=%d dist=%.2fm" % [seg["name"], seg["frames"], dist])
	if _preview:
		return
	var key: String = seg.get("key", "")
	if key == "idle" and not _h0_samples.is_empty():
		_h0 = _median(_h0_samples)
		_eval["h0_m"] = snappedf(_h0, 0.001)
	elif key in ["walk", "run"]:
		var target: float = seg["speed"]
		var steady_time := (int(seg["frames"]) - 60) / 60.0
		var actual := Vector2(
			_character.global_position.x - _steady_start_pos.x,
			_character.global_position.z - _steady_start_pos.z).length() / steady_time
		var entry := {
			"target_speed_mps": target,
			"actual_speed_mps": snappedf(actual, 0.001),
			"speed_error_pct": snappedf((actual - target) / target * 100.0, 0.1),
			"response_t50_s": snappedf(_delay50 / 60.0, 0.001) if _delay50 >= 0 else null,
			"response_t90_s": snappedf(_delay90 / 60.0, 0.001) if _delay90 >= 0 else null,
			"slip_samples": _slip_samples.size(),
		}
		if _slip_samples.size() >= 100:
			var sorted := _slip_samples.duplicate()
			sorted.sort()
			entry["slip_median_mps"] = snappedf(sorted[sorted.size() / 2], 0.001)
			entry["slip_p90_mps"] = snappedf(sorted[int(sorted.size() * 0.9)], 0.001)
			entry["slip_ratio"] = snappedf(sorted[sorted.size() / 2] / actual, 0.001)
		_eval[key] = entry
	elif key == "stop":
		if _stop_done_frame >= 0:
			_eval["stop_from_run"] = {
				"time_s": snappedf(_stop_done_frame / 60.0, 0.001),
				"distance_m": snappedf(Vector2(
					_stop_done_pos.x - _stop_start_pos.x,
					_stop_done_pos.z - _stop_start_pos.z).length(), 0.001),
			}
		else:
			_eval["stop_from_run"] = null
	elif key in ["turn90", "turn180"]:
		_eval[key + "_s"] = snappedf(_turn_done_frame / 60.0, 0.001) \
			if _turn_done_frame >= 0 else null


# --- コース生成 ---

func _build_course() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	_world.add_child(sun)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.10, 0.16, 0.25) if _preview else Color(0.55, 0.65, 0.75)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.72, 0.75)
	e.ambient_light_energy = 0.8
	env.environment = e
	_world.add_child(env)

	_box(Vector3(0, -0.5, 0), Vector3(70, 1, 70), Color.WHITE, true) # 地面（チェッカー）
	# 直線レーンの目盛り
	for i in 17:
		_box(Vector3(0, 0.005, 6 - i), Vector3(3, 0.01, 0.05), Color(0.9, 0.85, 0.3), false, false)
	_label3d("直線", Vector3(2.2, 0.1, 6))
	_label3d("旋回", Vector3(12.2, 0.1, 4))
	# 坂（20度、上りは-Z方向）
	var slope := _box(Vector3(-10, 0.72, 1.9), Vector3(3, 0.2, 4.8), _terrain_color(Color(0.55, 0.6, 0.65), Color(0.15, 0.17, 0.20)))
	slope.rotation_degrees.x = 20.0
	_box(Vector3(-10, 0.72, -1.6), Vector3(3, 1.44, 2.4), _terrain_color(Color(0.55, 0.6, 0.65), Color(0.15, 0.17, 0.20)))
	_label3d("坂", Vector3(-7.8, 0.1, 6))
	# 階段（8段、蹴上げ0.17、踏面0.28）と見えないランプ衝突判定
	for i in 8:
		var h := 0.17 * (i + 1)
		_box(Vector3(-18, h / 2.0, 2.6 - 0.28 * i), Vector3(3, h, 0.28), _terrain_color(Color(0.6, 0.58, 0.52), Color(0.18, 0.16, 0.13)), false, false)
	_box(Vector3(-18, 0.68, -0.4), Vector3(3, 1.36, 2.4), _terrain_color(Color(0.6, 0.58, 0.52), Color(0.18, 0.16, 0.13)))
	var ramp := _box(Vector3(-18, 0.68, 1.85), Vector3(3, 0.1, 2.67), Color.WHITE, false, true, true)
	ramp.rotation_degrees.x = rad_to_deg(atan2(1.36, 2.3))
	_label3d("階段", Vector3(-15.8, 0.1, 3.5))
	# 落下台
	_box(Vector3(18, 0.5, 4.5), Vector3(3, 1.0, 3.0), _terrain_color(Color(0.58, 0.62, 0.58), Color(0.14, 0.18, 0.15)))
	_label3d("落下", Vector3(20.2, 0.1, 5))


func _box(pos: Vector3, size: Vector3, color: Color, checker := false,
		collision := true, invisible := false) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	if collision:
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		body.add_child(shape)
	if not invisible:
		var mesh := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = size
		if checker:
			var mat := ShaderMaterial.new()
			mat.shader = preload("res://demo/checker.gdshader")
			if _preview:
				# 灰色マネキンとのコントラスト確保のため録画時だけ暗色にする。
				mat.set_shader_parameter("light_cell", Color(0.13, 0.15, 0.17))
				mat.set_shader_parameter("dark_cell", Color(0.07, 0.08, 0.10))
			bm.material = mat
		else:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = color
			mat.roughness = 1.0
			bm.material = mat
		mesh.mesh = bm
		body.add_child(mesh)
	_world.add_child(body)
	return body


func _terrain_color(normal: Color, recording: Color) -> Color:
	return recording if _preview else normal


func _label3d(text: String, pos: Vector3) -> void:
	var label := Label3D.new()
	label.text = text
	label.position = pos
	label.rotation_degrees.x = -90
	label.font_size = 96
	label.pixel_size = 0.005
	label.modulate = Color(0.85, 0.87, 0.90) if _preview else Color(0.15, 0.15, 0.18)
	_world.add_child(label)
