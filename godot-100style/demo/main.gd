extends Node3D
## 評価コース兼デモ。地形生成、プレイヤー入力、カメラ、
## 入力再生（--replay）と最小限の計測を持つ。キャラクター本体は
## input_direction と target_speed だけを受け取る。

const CharacterScene := preload("res://character/character.tscn")
const WALK := 0.912
const JOG := 1.779

var _character: CharacterBody3D
var _camera: Camera3D
var _label: Label
var _skeleton: Skeleton3D
var _foot_left := -1
var _foot_right := -1

var _replay := false
var _record := false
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

# 計測（区間ごと）
var _slide_samples: Array[float] = []
var _prev_feet: Array[Vector3] = []
var _foot_min_y := INF
var _seg_start_pos := Vector3.ZERO
var _delay50 := -1
var _delay90 := -1
var _csv: FileAccess


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_replay = "--replay" in args
	_record = "--record" in args
	_build_course()
	_character = CharacterScene.instantiate()
	add_child(_character)
	_character.global_position = Vector3(0, 0.1, 6)
	_skeleton = _character.get_node("Visual/gray_humanoid/Humanoid/Skeleton3D")
	_foot_left = _skeleton.find_bone("LeftFoot")
	_foot_right = _skeleton.find_bone("RightFoot")
	_camera = Camera3D.new()
	_camera.fov = 50.0
	add_child(_camera)
	var layer := CanvasLayer.new()
	add_child(layer)
	_label = Label.new()
	_label.position = Vector2(16, 12)
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_label.add_theme_constant_override("shadow_offset_x", 1)
	_label.add_theme_constant_override("shadow_offset_y", 1)
	layer.add_child(_label)
	if _replay:
		_segments = _make_segments()
		if _record:
			DirAccess.make_dir_recursive_absolute("res://demo/output")
			_csv = FileAccess.open("res://demo/output/replay.csv", FileAccess.WRITE)
			_csv.store_line("frame,segment,pos_x,pos_y,pos_z,speed,yaw_deg,foot_l_y,foot_r_y")
		_next_segment()


func _physics_process(_delta: float) -> void:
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
		{"name": "idle", "frames": 120, "pos": Vector3(0, 0.1, 6), "dir": none, "speed": 0.0, "cam": "side"},
		{"name": "walk", "frames": 240, "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "jog", "frames": 240, "dir": fwd, "speed": JOG, "cam": "side"},
		{"name": "stop", "frames": 150, "dir": none, "speed": 0.0, "cam": "side"},
		{"name": "idle_short", "frames": 18, "pos": Vector3(0, 0.1, 6), "dir": none, "speed": 0.0, "cam": "side"},
		{"name": "walk_start_a", "frames": 180, "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "idle_long", "frames": 102, "pos": Vector3(0, 0.1, 6), "dir": none, "speed": 0.0, "cam": "side"},
		{"name": "walk_start_b", "frames": 180, "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "turn90_a", "frames": 150, "pos": Vector3(10, 0.1, 4), "dir": fwd, "speed": WALK, "cam": "diag"},
		{"name": "turn90_b", "frames": 180, "dir": right, "speed": WALK, "cam": "diag"},
		{"name": "turn180", "frames": 240, "dir": left, "speed": WALK, "cam": "diag"},
		{"name": "slope_up", "frames": 420, "pos": Vector3(-10, 0.1, 6), "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "slope_down", "frames": 420, "dir": back, "speed": WALK, "cam": "side"},
		{"name": "stairs_up", "frames": 300, "pos": Vector3(-18, 0.1, 3.5), "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "stairs_down", "frames": 300, "dir": back, "speed": WALK, "cam": "side"},
		{"name": "drop", "frames": 240, "pos": Vector3(18, 1.1, 5), "dir": fwd, "speed": WALK, "cam": "side"},
		{"name": "idle_end", "frames": 90, "dir": none, "speed": 0.0, "cam": "side"},
	]


func _next_segment() -> void:
	if _segment_index >= 0:
		_report_segment(_segments[_segment_index])
	_segment_index += 1
	_segment_frame = 0
	_slide_samples.clear()
	_prev_feet.clear()
	_foot_min_y = INF
	_delay50 = -1
	_delay90 = -1
	if _segment_index >= _segments.size():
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
	var target := _character.global_position + Vector3(0, 1.0, 0)
	if _replay:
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
	var target: float = seg.get("speed", 0.0)
	if target > 0.0:
		if _delay50 < 0 and speed >= target * 0.5:
			_delay50 = _segment_frame
		if _delay90 < 0 and speed >= target * 0.9:
			_delay90 = _segment_frame
	if _prev_feet.size() == 2 and _character.is_on_floor() and target > 0.0 and speed > target * 0.9:
		for i in 2:
			var dy: float = feet[i].y - _character.global_position.y
			_foot_min_y = minf(_foot_min_y, dy)
			if dy < 0.12:
				var d: Vector3 = feet[i] - _prev_feet[i]
				_slide_samples.append(Vector2(d.x, d.z).length() * 60.0)
	_prev_feet = feet
	if _csv and not seg.is_empty():
		_csv.store_line("%d,%s,%.3f,%.3f,%.3f,%.3f,%.1f,%.3f,%.3f" % [_frame, seg["name"],
				_character.global_position.x, _character.global_position.y,
				_character.global_position.z, speed,
				rad_to_deg(_character.rotation.y), feet[0].y, feet[1].y])


func _report_segment(seg: Dictionary) -> void:
	var dist := _character.global_position.distance_to(_seg_start_pos)
	var line := "SEGMENT %s frames=%d dist=%.2fm" % [seg["name"], seg["frames"], dist]
	if _delay50 >= 0:
		line += " delay50=%dms delay90=%dms" % [_delay50 * 1000 / 60, _delay90 * 1000 / 60]
	if seg["name"] in ["walk", "jog"] and _slide_samples.size() > 30:
		var sorted := _slide_samples.duplicate()
		sorted.sort()
		var median: float = sorted[sorted.size() / 2]
		var p90: float = sorted[int(sorted.size() * 0.9)]
		line += " slide_median=%.3f slide_p90=%.3f foot_min_y=%.3f" % [median, p90, _foot_min_y]
	print(line)


# --- コース生成 ---

func _build_course() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.55, 0.65, 0.75)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.72, 0.75)
	e.ambient_light_energy = 0.8
	env.environment = e
	add_child(env)

	_box(Vector3(0, -0.5, 0), Vector3(70, 1, 70), Color.WHITE, true) # 地面（チェッカー）
	# 直線レーンの目盛り
	for i in 17:
		_box(Vector3(0, 0.005, 6 - i), Vector3(3, 0.01, 0.05), Color(0.9, 0.85, 0.3), false, false)
	_label3d("直線", Vector3(2.2, 0.1, 6))
	_label3d("旋回", Vector3(12.2, 0.1, 4))
	# 坂（20度、上りは-Z方向）
	var slope := _box(Vector3(-10, 0.72, 1.9), Vector3(3, 0.2, 4.8), Color(0.55, 0.6, 0.65))
	slope.rotation_degrees.x = 20.0
	_box(Vector3(-10, 0.72, -1.6), Vector3(3, 1.44, 2.4), Color(0.55, 0.6, 0.65))
	_label3d("坂", Vector3(-7.8, 0.1, 6))
	# 階段（8段、蹴上げ0.17、踏面0.28）と見えないランプ衝突判定
	for i in 8:
		var h := 0.17 * (i + 1)
		_box(Vector3(-18, h / 2.0, 2.6 - 0.28 * i), Vector3(3, h, 0.28), Color(0.6, 0.58, 0.52), false, false)
	_box(Vector3(-18, 0.68, -0.4), Vector3(3, 1.36, 2.4), Color(0.6, 0.58, 0.52))
	var ramp := _box(Vector3(-18, 0.68, 1.85), Vector3(3, 0.1, 2.67), Color.WHITE, false, true, true)
	ramp.rotation_degrees.x = rad_to_deg(atan2(1.36, 2.3))
	_label3d("階段", Vector3(-15.8, 0.1, 3.5))
	# 落下台
	_box(Vector3(18, 0.5, 4.5), Vector3(3, 1.0, 3.0), Color(0.58, 0.62, 0.58))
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
			bm.material = mat
		else:
			var mat := StandardMaterial3D.new()
			mat.albedo_color = color
			mat.roughness = 1.0
			bm.material = mat
		mesh.mesh = bm
		body.add_child(mesh)
	add_child(body)
	return body


func _label3d(text: String, pos: Vector3) -> void:
	var label := Label3D.new()
	label.text = text
	label.position = pos
	label.rotation_degrees.x = -90
	label.font_size = 96
	label.pixel_size = 0.005
	label.modulate = Color(0.15, 0.15, 0.18)
	add_child(label)
