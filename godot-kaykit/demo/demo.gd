extends Node3D
## 評価コース兼デモ。入力とカメラはここが受け持ち、キャラクターへは
## 方向と目標速度だけを渡す。
##
## 操作: WASD 移動（カメラ基準）、Shift 走行、Space ジャンプ、
## Ctrl しゃがみ、F 向き固定の切替、Q/E 日常動作の選択、R 再生、
## 右ドラッグ 視点回転、ホイール 距離。
## 引数: --replay で共通シナリオを入力再生し、計測要約を表示して終了する。
## --camera=side|front|diag で評価用カメラ（方向固定、位置追従）にする。

const CHARACTER_SCENE := preload("res://character/character.tscn")

# 日常動作ギャラリー。[名前, クリップ列, 位置, 向き(度), 前進速度]
# 位置合わせは展示のための舞台設定で、相互作用の実装ではない。
const GALLERY: Array = [
	["椅子座り", [["Sit_Chair_Down", 0.0], ["Sit_Chair_Idle", 1.0],
		["Sit_Chair_StandUp", 0.0]], Vector3(3.0, 0, 6.0), 180.0, 0.0],
	["床座り", [["Sit_Floor_Down", 0.0], ["Sit_Floor_Idle", 1.0],
		["Sit_Floor_StandUp", 0.0]], Vector3(3.0, 0, 3.0), 180.0, 0.0],
	["横になる", [["Lie_Down", 0.0], ["Lie_Idle", 1.0],
		["Lie_StandUp", 0.0]], Vector3(3.0, 0, 0.0), 180.0, 0.0],
	["拾う", [["PickUp", 0.3]], Vector3(3.0, 0, -3.0), 180.0, 0.0],
	["手振り", [["Waving", 0.5]], Vector3(3.0, 0, -6.0), 180.0, 0.0],
	["歓声", [["Cheering", 0.5]], Vector3(3.0, 0, -9.0), 180.0, 0.0],
	["投げる", [["Throw", 0.3]], Vector3(3.0, 0, -12.0), 180.0, 0.0],
	["使う", [["Use_Item", 0.3]], Vector3(3.0, 0, -15.0), 180.0, 0.0],
	["腕立て伏せ", [["Push_Ups", 1.0]], Vector3(3.0, 0, -18.0), 180.0, 0.0],
	["腹筋", [["Sit_Ups", 1.0]], Vector3(3.0, 0, -21.0), 180.0, 0.0],
	["這う", [["Crawling", 2.0]], Vector3(3.0, 0, -24.0), 180.0, 0.5],
	["転倒", [["Death_A", 1.0]], Vector3(3.0, 0, -27.0), 180.0, 0.0],
]

var _character: CharacterBody3D
var _camera: Camera3D
var _hud: Label
var _camera_yaw := PI # キャラクターの後方（+Z側）から見る
var _camera_pitch := deg_to_rad(-18.0)
var _camera_distance := 5.5
var _facing_fixed := false
var _gallery_index := 0
var _eval_camera := "" # "", "side", "front", "diag"
var _replay := false
var _preview := false
var _scenario: Array = []
var _phase_index := -1
var _phase_time := 0.0
var _metrics: Dictionary = {}
var _foot_prev := {"l": Vector3.ZERO, "r": Vector3.ZERO}
var _foot_slip_samples: Array[float] = []
var _foot_y_min := 99.0
var _foot_y_max := 0.0
var _response_start := -1.0
var _response_time := -1.0
var _elapsed := 0.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--replay":
			_replay = true
		elif arg == "--preview":
			_replay = true
			_preview = true
		elif arg.begins_with("--camera="):
			_eval_camera = arg.trim_prefix("--camera=")
	_build_environment()
	_build_course()
	_character = CHARACTER_SCENE.instantiate()
	_character.position = Vector3(0, 0.1, 8.0)
	_character.rotation.y = PI # -Z を向く
	add_child(_character)
	_camera = Camera3D.new()
	_camera.fov = 50.0
	add_child(_camera)
	_build_hud()
	if _replay:
		_start_scenario()


func _build_environment() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.55, 0.65, 0.75)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.7, 0.75, 0.8)
	environment.ambient_light_energy = 0.8
	env.environment = environment
	add_child(env)


func _box(parent: Node, pos: Vector3, size: Vector3, color: Color,
		collide := true) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	box.material = material
	mesh.mesh = box
	mesh.position = pos
	parent.add_child(mesh)
	if collide:
		var body := StaticBody3D.new()
		var shape_node := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		shape_node.shape = shape
		body.add_child(shape_node)
		body.position = pos
		parent.add_child(body)
	return mesh


func _build_course() -> void:
	var course := Node3D.new()
	course.name = "Course"
	add_child(course)
	var ground := Color(0.45, 0.5, 0.45)
	var lane := Color(0.6, 0.6, 0.58)
	var mark := Color(0.9, 0.85, 0.4)
	var prop := Color(0.55, 0.4, 0.3)
	# 地面と直線レーン（z=10 から z=-30）。1m間隔の目印を置く。
	_box(course, Vector3(0, -0.25, -10), Vector3(24, 0.5, 48), ground)
	_box(course, Vector3(0, 0.01, -10), Vector3(4, 0.02, 42), lane, false)
	for i in range(41):
		_box(course, Vector3(0, 0.02, 10.0 - i), Vector3(4, 0.02, 0.08),
			mark, false)
	# 坂（x=-5 のレーン）。見た目と当たり判定を同じ斜面にする。
	var slope := _box(course, Vector3(-5, 0.75, -6), Vector3(3, 0.3, 8),
		Color(0.5, 0.55, 0.6))
	slope.rotation.x = deg_to_rad(18.0)
	var slope_body := course.get_child(course.get_child_count() - 1) as Node3D
	slope_body.rotation.x = deg_to_rad(18.0)
	_box(course, Vector3(-5, 1.9, -12), Vector3(3, 0.3, 4),
		Color(0.5, 0.55, 0.6))
	# 階段（x=-5、坂の先）。段の見た目に坂状の当たり判定を重ねる。
	for i in range(8):
		_box(course, Vector3(-5, 0.085 + i * 0.17, -16.0 - i * 0.28),
			Vector3(3, 0.17, 0.28), Color(0.65, 0.6, 0.55), false)
	var stair_ramp := _box(course, Vector3(-5, 0.6, -17.0),
		Vector3(3, 0.2, 3.2), Color(0, 0, 0, 0), true)
	stair_ramp.visible = false
	stair_ramp.rotation.x = deg_to_rad(31.0)
	var ramp_body := course.get_child(course.get_child_count() - 1) as Node3D
	ramp_body.rotation.x = deg_to_rad(31.0)
	# しゃがみ通路（x=6）。高さ1.1mの梁の下を通る。
	_box(course, Vector3(8.5, 1.25, -4), Vector3(3, 0.3, 6),
		Color(0.6, 0.45, 0.4))
	_box(course, Vector3(7.1, 0.55, -4), Vector3(0.2, 1.1, 6), prop)
	_box(course, Vector3(9.9, 0.55, -4), Vector3(0.2, 1.1, 6), prop)
	# 椅子（ギャラリーの椅子座り用）。座面高さ0.45m。
	_box(course, Vector3(3.0, 0.45, 6.35), Vector3(0.55, 0.08, 0.55), prop)
	_box(course, Vector3(3.0, 0.85, 6.65), Vector3(0.55, 0.9, 0.08), prop)
	for dx in [-0.22, 0.22]:
		for dz in [-0.22, 0.22]:
			_box(course, Vector3(3.0 + dx, 0.22, 6.35 + dz),
				Vector3(0.06, 0.45, 0.06), prop, false)
	# 拾う対象の小物。
	_box(course, Vector3(3.0, 0.15, -3.7), Vector3(0.3, 0.3, 0.3),
		Color(0.8, 0.5, 0.2), false)
	# 段差（ジャンプと落下の確認用）。
	_box(course, Vector3(-2.5, 0.4, 4.0), Vector3(2, 0.8, 2),
		Color(0.55, 0.55, 0.6))


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	_hud = Label.new()
	_hud.position = Vector2(16, 12)
	_hud.add_theme_font_size_override("font_size", 20)
	_hud.add_theme_color_override("font_shadow_color", Color.BLACK)
	layer.add_child(_hud)


func _unhandled_input(event: InputEvent) -> void:
	if _replay:
		return
	if event is InputEventMouseMotion and \
			Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		var motion := event as InputEventMouseMotion
		_camera_yaw -= motion.relative.x * 0.005
		_camera_pitch = clampf(_camera_pitch - motion.relative.y * 0.005,
			deg_to_rad(-60.0), deg_to_rad(10.0))
	if event is InputEventMouseButton and event.pressed:
		var button := event as InputEventMouseButton
		if button.button_index == MOUSE_BUTTON_WHEEL_UP:
			_camera_distance = maxf(2.5, _camera_distance - 0.5)
		elif button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_camera_distance = minf(10.0, _camera_distance + 0.5)
	if event is InputEventKey and event.pressed and not event.echo:
		var key := (event as InputEventKey).keycode
		if key == KEY_SPACE:
			_character.jump()
		elif key == KEY_F:
			_facing_fixed = not _facing_fixed
			_character.set_facing_fixed(_facing_fixed, _character.rotation.y)
		elif key == KEY_Q:
			_gallery_index = wrapi(_gallery_index - 1, 0, GALLERY.size())
		elif key == KEY_E:
			_gallery_index = wrapi(_gallery_index + 1, 0, GALLERY.size())
		elif key == KEY_R:
			_play_gallery(_gallery_index)


func _play_gallery(index: int) -> void:
	var item: Array = GALLERY[index]
	_character.position = item[2] + Vector3(0, 0.05, 0)
	_character.rotation.y = deg_to_rad(item[3])
	_character.velocity = Vector3.ZERO
	var forward := Vector3(sin(_character.rotation.y), 0,
		cos(_character.rotation.y))
	_character.play_sequence(item[1], forward * item[4])


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if _replay:
		_update_scenario(delta)
	else:
		_update_input()
	_update_camera()
	_update_hud()
	_sample_foot_slip(delta)


func _update_input() -> void:
	if _character.is_busy():
		return
	var input := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		input.y -= 1.0
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		input.y += 1.0
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		input.x -= 1.0
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		input.x += 1.0
	var crouch := Input.is_key_pressed(KEY_CTRL)
	_character.set_crouch(crouch)
	if input == Vector2.ZERO:
		_character.stop()
		return
	var forward := Vector3(sin(_camera_yaw), 0, cos(_camera_yaw))
	var right := Vector3(forward.z, 0, -forward.x)
	var direction := (right * input.x - forward * input.y).normalized()
	var speed: float = _character.RUN_SPEED \
		if Input.is_key_pressed(KEY_SHIFT) else _character.WALK_SPEED
	if crouch:
		speed = _character.CROUCH_SPEED
	elif _facing_fixed:
		var character_forward := Vector3(sin(_character.rotation.y), 0,
			cos(_character.rotation.y))
		if direction.dot(character_forward) < -0.7:
			speed = _character.BACK_SPEED
		elif absf(direction.dot(Vector3(character_forward.z, 0,
				-character_forward.x))) > 0.7:
			speed = _character.STRAFE_SPEED
	_character.set_move(direction, speed)


func _update_camera() -> void:
	var target: Vector3 = _character.global_position + Vector3(0, 1.2, 0)
	if _eval_camera != "":
		# 評価用: 方向は固定し、位置だけ追従する。
		var offset := Vector3(6.5, 1.6, 0)
		if _eval_camera == "front":
			offset = Vector3(0, 1.6, -6.5)
		elif _eval_camera == "diag":
			offset = Vector3(4.6, 2.2, 4.6)
		_camera.global_position = target + offset
		_camera.look_at(target)
		return
	var offset := Vector3(
		sin(_camera_yaw) * cos(_camera_pitch),
		-sin(_camera_pitch),
		cos(_camera_yaw) * cos(_camera_pitch)) * _camera_distance
	_camera.global_position = target + offset
	_camera.look_at(target)


func _update_hud() -> void:
	var speed: float = _character.horizontal_speed()
	var text := "速度 %.2f m/s" % speed
	if _replay and _phase_index >= 0 and _phase_index < _scenario.size():
		text += "  |  " + str(_scenario[_phase_index].get("name", ""))
	elif not _replay:
		text += "  |  日常動作: %s (Q/E選択、R再生)" % GALLERY[_gallery_index][0]
		if _facing_fixed:
			text += "  |  向き固定"
	_hud.text = text


# --- 共通シナリオの入力再生と計測 ---

func _start_scenario() -> void:
	# 各区間は到達位置または時間で終わる。速度はクリップの自然速度に合わせる。
	_scenario = [
		{"name": "待機", "duration": 5.0},
		{"name": "歩行", "to": Vector3(0, 0, 0), "speed": _character.WALK_SPEED,
			"measure": "walk"},
		{"name": "走行", "to": Vector3(0, 0, -14), "speed": _character.RUN_SPEED,
			"measure": "run"},
		{"name": "減速停止", "duration": 2.0},
		{"name": "90度転換", "to": Vector3(4, 0, -14),
			"speed": _character.WALK_SPEED},
		{"name": "180度転換", "to": Vector3(-4, 0, -14),
			"speed": _character.WALK_SPEED},
		{"name": "後退", "teleport": Vector3(0, 0.1, -6), "yaw": PI,
			"fixed": true, "to": Vector3(0, 0, -3),
			"speed": _character.BACK_SPEED},
		{"name": "横移動", "fixed": true, "to": Vector3(3, 0, -3),
			"speed": _character.STRAFE_SPEED},
		{"name": "坂", "teleport": Vector3(-5, 0.1, -1), "yaw": PI,
			"to": Vector3(-5, 0, -12), "speed": _character.WALK_SPEED},
		{"name": "階段", "teleport": Vector3(-5, 0.1, -14.5), "yaw": PI,
			"to": Vector3(-5, 0, -19.5), "speed": _character.WALK_SPEED},
		{"name": "ジャンプ", "teleport": Vector3(0, 0.1, 2), "yaw": PI,
			"jump": true, "duration": 2.0},
		{"name": "しゃがみ", "teleport": Vector3(8.5, 0.1, 0), "yaw": PI,
			"crouch": true, "to": Vector3(8.5, 0, -8),
			"speed": _character.CROUCH_SPEED},
		{"name": "椅子座り", "gallery": 0},
		{"name": "床座り", "gallery": 1},
		{"name": "横になる", "gallery": 2},
		{"name": "拾う", "gallery": 3},
		{"name": "手振り", "gallery": 4},
		{"name": "投げる", "gallery": 6},
		{"name": "這う", "gallery": 10},
		{"name": "転倒", "gallery": 11},
	]
	if _preview:
		_scenario = [
			{"name": "待機", "duration": 1.0},
			{"name": "歩行", "to": Vector3(0, 0, 2),
				"speed": _character.WALK_SPEED, "measure": "walk"},
			{"name": "走行", "to": Vector3(0, 0, -6),
				"speed": _character.RUN_SPEED, "measure": "run"},
			{"name": "減速停止", "duration": 1.5},
			{"name": "椅子座り", "gallery": 0},
			{"name": "手振り", "gallery": 4},
		]
	_metrics = {"phases": []}
	_next_phase()


func _next_phase() -> void:
	_phase_index += 1
	_phase_time = 0.0
	if _phase_index >= _scenario.size():
		_finish_scenario()
		return
	var phase: Dictionary = _scenario[_phase_index]
	if phase.has("teleport"):
		_character.position = phase["teleport"]
		_character.velocity = Vector3.ZERO
	if phase.has("yaw"):
		_character.rotation.y = phase["yaw"]
	_character.set_facing_fixed(phase.get("fixed", false),
		_character.rotation.y)
	_character.set_crouch(phase.get("crouch", false))
	if phase.has("gallery"):
		_play_gallery(phase["gallery"])
	elif phase.has("jump"):
		_character.stop()
		_character.jump()
	elif not phase.has("to"):
		_character.stop()
	if phase.get("measure", "") == "walk":
		_response_start = _elapsed
		_response_time = -1.0


func _update_scenario(delta: float) -> void:
	if _phase_index < 0 or _phase_index >= _scenario.size():
		return
	_phase_time += delta
	var phase: Dictionary = _scenario[_phase_index]
	if _response_start >= 0.0 and _response_time < 0.0 and \
			_character.horizontal_speed() >= _character.WALK_SPEED * 0.9:
		_response_time = _elapsed - _response_start
	var done := false
	if phase.has("gallery"):
		done = not _character.is_busy() and _phase_time > 0.5
	elif phase.has("to"):
		var target: Vector3 = phase["to"]
		var to_target := target - _character.global_position
		to_target.y = 0.0
		if to_target.length() < 0.35 or _phase_time > 30.0:
			done = true
		else:
			_character.set_move(to_target, phase["speed"])
	elif _phase_time >= phase.get("duration", 1.0):
		done = true
	if done:
		_metrics["phases"].append({
			"name": phase["name"],
			"seconds": snappedf(_phase_time, 0.01),
			"position": str(_character.global_position.snapped(Vector3.ONE * 0.01)),
		})
		_character.stop()
		_next_phase()


func _sample_foot_slip(delta: float) -> void:
	# 平坦面を定常移動している間だけ、接地に近い足の水平速度を集める。
	var speed: float = _character.horizontal_speed()
	var measuring: bool = _replay and _phase_index >= 0 and \
		_phase_index < _scenario.size() and \
		_scenario[_phase_index].get("measure", "") != ""
	for side in ["l", "r"]:
		var pos: Vector3 = _character.foot_position(side)
		if measuring and speed > 0.5:
			_foot_y_min = minf(_foot_y_min, pos.y)
			_foot_y_max = maxf(_foot_y_max, pos.y)
		if measuring and delta > 0.0 and speed > 0.5:
			var foot_velocity: Vector3 = (pos - _foot_prev[side]) / delta
			if pos.y < 0.06 and absf(foot_velocity.y) < 0.15:
				_foot_slip_samples.append(
					Vector2(foot_velocity.x, foot_velocity.z).length())
		_foot_prev[side] = pos


func _finish_scenario() -> void:
	var slip_mean := 0.0
	var slip_max := 0.0
	if not _foot_slip_samples.is_empty():
		var total := 0.0
		for sample in _foot_slip_samples:
			total += sample
			slip_max = maxf(slip_max, sample)
		slip_mean = total / _foot_slip_samples.size()
	_metrics["foot_slip_mean_mps"] = snappedf(slip_mean, 0.001)
	_metrics["foot_slip_max_mps"] = snappedf(slip_max, 0.001)
	_metrics["foot_slip_samples"] = _foot_slip_samples.size()
	_metrics["foot_y_range"] = [snappedf(_foot_y_min, 0.001),
		snappedf(_foot_y_max, 0.001)]
	_metrics["response_to_walk_90pct_s"] = snappedf(_response_time, 0.01)
	_metrics["total_seconds"] = snappedf(_elapsed, 0.01)
	print("KAYKIT_REPLAY_SUMMARY ", JSON.stringify(_metrics))
	get_tree().quit(0)
