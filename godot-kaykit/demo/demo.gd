extends Node3D
## 評価コース兼デモ。入力とカメラはここが受け持ち、キャラクターへは
## 方向と目標速度だけを渡す。
##
## 操作: WASD 移動（カメラ基準）、Shift 走行、Space ジャンプ、
## Ctrl しゃがみ、F 向き固定の切替、Q/E 日常動作の選択、R 再生、
## 右ドラッグ 視点回転、ホイール 距離。
## 引数: --replay で共通シナリオを入力再生し、計測要約を表示して終了する。
## --camera=side|front|diag で評価用カメラ（方向固定、位置追従）にする。
## --gallery で日常動作12項目を順に再生する（計測はしない）。
## --capture=<dir> でSubViewportの映像を連番PNGへ保存する
## （--capture-stride=<n> でnフレームごとに1枚）。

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
var _gallery := false
var _capture_dir := ""
var _capture_stride := 1
var _capture_frame := 0
var _capture_count := 0
var _capture_viewport: SubViewport
var _gallery_label: Label
var _scenario: Array = []
var _phase_index := -1
var _phase_time := 0.0
var _metrics: Dictionary = {}
# docs/evaluation.mdの共通定義による計測
var _eval := {}
var _skeleton: Skeleton3D
var _ankle_left := -1
var _ankle_right := -1
var _h0_samples: Array[float] = []
var _h0 := -1.0
var _slip_samples: Array[float] = []
var _prev_feet: Array[Vector3] = []
var _phase_start_elapsed := 0.0
var _steady_start_pos := Vector3.ZERO
var _steady_start_time := -1.0
var _delay50 := -1.0
var _delay90 := -1.0
var _stop_start_pos := Vector3.ZERO
var _stop_still_time := 0.0
var _stop_done_time := -1.0
var _stop_done_pos := Vector3.ZERO
var _turn_target := Vector3.ZERO
var _turn_done_time := -1.0
var _elapsed := 0.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--replay":
			_replay = true
		elif arg == "--preview":
			_replay = true
			_preview = true
		elif arg == "--gallery":
			_replay = true
			_gallery = true
		elif arg.begins_with("--camera="):
			_eval_camera = arg.trim_prefix("--camera=")
		elif arg.begins_with("--capture-stride="):
			_capture_stride = maxi(1,
				int(arg.trim_prefix("--capture-stride=")))
		elif arg.begins_with("--capture="):
			_capture_dir = arg.trim_prefix("--capture=")
	_build_environment()
	_build_course()
	_character = CHARACTER_SCENE.instantiate()
	_character.position = Vector3(0, 0.1, 8.0)
	_character.rotation.y = PI # -Z を向く
	add_child(_character)
	_camera = Camera3D.new()
	_camera.fov = 50.0
	if _capture_dir != "":
		_build_capture()
		_capture_viewport.add_child(_camera)
	else:
		add_child(_camera)
	_skeleton = _find_skeleton(_character)
	if _skeleton:
		_ankle_left = _skeleton.find_bone("foot.l")
		_ankle_right = _skeleton.find_bone("foot.r")
	_build_hud()
	_hud.visible = not _preview and not _gallery
	if _replay:
		_start_scenario()


func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var found := _find_skeleton(child)
		if found:
			return found
	return null


func _ankle_positions() -> Array[Vector3]:
	if not _skeleton or _ankle_left < 0 or _ankle_right < 0:
		return []
	return [
		_skeleton.global_transform * _skeleton.get_bone_global_pose(_ankle_left).origin,
		_skeleton.global_transform * _skeleton.get_bone_global_pose(_ankle_right).origin,
	]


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
	# 椅子（ギャラリーの椅子座り用）。座り姿勢の実測（腰の高さ約0.68m、
	# 足裏の高さ約0.53m、腰の前後位置z約6.52m）に合わせ、座面を広く高くし、
	# 短い脚が届く足置きを付ける。デフォルメ体向けの寸法で、実寸の椅子ではない。
	_box(course, Vector3(3.0, 0.51, 6.45), Vector3(0.85, 0.08, 0.8), prop, false)
	_box(course, Vector3(3.0, 0.95, 6.87), Vector3(0.85, 0.95, 0.08), prop, false)
	for dx in [-0.36, 0.36]:
		for dz in [-0.33, 0.33]:
			_box(course, Vector3(3.0 + dx, 0.24, 6.45 + dz),
				Vector3(0.08, 0.48, 0.08), prop, false)
	# 足置き。座り姿勢で浮く足裏（高さ約0.53m）の下に置く。
	_box(course, Vector3(3.0, 0.47, 6.02), Vector3(0.8, 0.06, 0.18), prop, false)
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


# 画面ロック中でも撮れるよう、撮影はSubViewportの強制描画で行う。
# ワールドはメインと共有し、撮影用カメラと動作名ラベルだけを中に入れる。
func _build_capture() -> void:
	DirAccess.make_dir_recursive_absolute(_capture_dir)
	_capture_viewport = SubViewport.new()
	_capture_viewport.size = Vector2i(1280, 720)
	_capture_viewport.render_target_update_mode = \
		SubViewport.UPDATE_ALWAYS
	add_child(_capture_viewport)
	var layer := CanvasLayer.new()
	_capture_viewport.add_child(layer)
	_gallery_label = Label.new()
	_gallery_label.position = Vector2(24, 18)
	_gallery_label.add_theme_font_size_override("font_size", 32)
	_gallery_label.add_theme_color_override("font_color", Color.WHITE)
	_gallery_label.add_theme_color_override("font_shadow_color",
		Color.BLACK)
	var background := StyleBoxFlat.new()
	background.bg_color = Color(0, 0, 0, 0.45)
	background.content_margin_left = 14.0
	background.content_margin_right = 14.0
	background.content_margin_top = 6.0
	background.content_margin_bottom = 6.0
	_gallery_label.add_theme_stylebox_override("normal", background)
	_gallery_label.visible = _gallery
	layer.add_child(_gallery_label)


func _capture_image() -> void:
	if _capture_dir == "":
		return
	if _capture_frame % _capture_stride == 0:
		RenderingServer.force_draw(false)
		var image := _capture_viewport.get_texture().get_image()
		_capture_count += 1
		image.save_png(_capture_dir.path_join(
			"frame%08d.png" % _capture_count))
	_capture_frame += 1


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


func _stage_gallery(index: int) -> void:
	var item: Array = GALLERY[index]
	_character.position = item[2] + Vector3(0, 0.05, 0)
	_character.rotation.y = deg_to_rad(item[3])
	_character.velocity = Vector3.ZERO


func _play_gallery_sequence(index: int) -> void:
	var item: Array = GALLERY[index]
	var forward := Vector3(sin(_character.rotation.y), 0,
		cos(_character.rotation.y))
	_character.play_sequence(item[1], forward * item[4])


func _play_gallery(index: int) -> void:
	_stage_gallery(index)
	_play_gallery_sequence(index)


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if _replay:
		_update_scenario(delta)
	else:
		_update_input()
	_update_camera()
	_update_hud()
	_sample_foot_slip(delta)
	_capture_image()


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
	var target: Vector3 = _character.global_position + Vector3(0, 1.1, 0)
	if _eval_camera != "":
		# docs/evaluation.mdの共通カメラが基準。方向は固定し、位置だけ追従する。
		# ただしデフォルメ体は頭が大きく画面占有率が他実装より大きいため、
		# 距離だけを1.25倍に引く局所逸脱とする（FOV・注視点・追従は共通）。
		var offset := Vector3(6.9, 0.6, 0)
		if _eval_camera == "front":
			offset = Vector3(0, 0.6, -6.9)
		elif _eval_camera == "diag":
			offset = Vector3(4.9, 1.6, 4.9)
			if _gallery:
				# 静止した日常動作は正面寄り斜めから見る。
				# 距離・高さ・注視点は代表カットと同じ。
				offset = Vector3(4.9, 1.6, -4.9)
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
		# 代表カット用。待機、歩行、走行、停止、90度方向転換、坂、階段。
		_scenario = [
			{"name": "待機", "duration": 1.0},
			{"name": "歩行", "to": Vector3(0, 0, -2), "speed": _character.WALK_SPEED,
				"duration": 3.0},
			{"name": "走行", "to": Vector3(0, 0, -14), "speed": _character.RUN_SPEED,
				"duration": 3.0},
			{"name": "停止", "duration": 1.5},
			{"name": "転換前進", "to": Vector3(0, 0, -8),
				"speed": _character.WALK_SPEED, "duration": 1.5},
			{"name": "90度転換", "to": Vector3(4, 0, -8),
				"speed": _character.WALK_SPEED, "duration": 2.5},
			{"name": "坂", "teleport": Vector3(-5, 0.1, -4), "yaw": PI,
				"to": Vector3(-5, 0, -12), "speed": _character.WALK_SPEED,
				"duration": 3.0},
			{"name": "階段", "teleport": Vector3(-5, 0.1, -15.2), "yaw": PI,
				"to": Vector3(-5, 0, -19.5), "speed": _character.WALK_SPEED,
				"duration": 3.0},
			{"name": "待機", "duration": 1.0},
		]
	elif _gallery:
		# 日常動作12項目。各項目の前に待機0.4秒（ラベルと開始姿勢の
		# 提示）、後に0.25秒（区切り）を置く。転倒は倒れた姿勢で
		# 終えるため末尾の区切りを置かない。
		_scenario = []
		for i in GALLERY.size():
			_scenario.append({"name": GALLERY[i][0],
				"gallery_stage": i, "gallery_index": i,
				"duration": 0.4})
			_scenario.append({"name": GALLERY[i][0],
				"gallery": i, "gallery_index": i})
			if i < GALLERY.size() - 1:
				_scenario.append({"name": GALLERY[i][0],
					"gallery_index": i, "duration": 0.25})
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
	if _gallery and _gallery_label and phase.has("gallery_index"):
		_gallery_label.text = "%d/%d　%s" % [
			phase["gallery_index"] + 1, GALLERY.size(), phase["name"]]
	if phase.has("gallery_stage"):
		_stage_gallery(phase["gallery_stage"])
		_character.stop()
	elif phase.has("gallery"):
		if _gallery:
			_play_gallery_sequence(phase["gallery"])
		else:
			_play_gallery(phase["gallery"])
	elif phase.has("jump"):
		_character.stop()
		_character.jump()
	elif not phase.has("to"):
		_character.stop()
	_phase_start_elapsed = _elapsed
	_slip_samples.clear()
	_prev_feet.clear()
	_steady_start_time = -1.0
	_delay50 = -1.0
	_delay90 = -1.0
	_stop_start_pos = _character.global_position
	_stop_still_time = 0.0
	_stop_done_time = -1.0
	_turn_done_time = -1.0
	_turn_target = Vector3.ZERO
	if phase["name"] == "90度転換":
		_turn_target = Vector3(1, 0, 0)
	elif phase["name"] == "180度転換":
		_turn_target = Vector3(-1, 0, 0)


func _update_scenario(delta: float) -> void:
	if _phase_index < 0 or _phase_index >= _scenario.size():
		return
	_phase_time += delta
	var phase: Dictionary = _scenario[_phase_index]
	_sample_eval(delta, phase)
	var done := false
	if phase.has("gallery"):
		done = not _character.is_busy() and _phase_time > 0.5
	elif phase.has("to"):
		var target: Vector3 = phase["to"]
		var to_target := target - _character.global_position
		to_target.y = 0.0
		if to_target.length() < 0.35 or _phase_time > 30.0 or \
				(phase.has("duration") and _phase_time >= phase["duration"]):
			done = true
		else:
			_character.set_move(to_target, phase["speed"])
	elif _phase_time >= phase.get("duration", 1.0):
		done = true
	if done:
		_record_eval(phase)
		_metrics["phases"].append({
			"name": phase["name"],
			"seconds": snappedf(_phase_time, 0.01),
			"position": str(_character.global_position.snapped(Vector3.ONE * 0.01)),
		})
		_character.stop()
		_next_phase()


func _sample_foot_slip(_delta: float) -> void:
	pass # 計測は_sample_evalで行う


func _median(values: Array[float]) -> float:
	if values.is_empty():
		return -1.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


func _sample_eval(delta: float, phase: Dictionary) -> void:
	var feet := _ankle_positions()
	var speed: float = _character.horizontal_speed()
	var measure: String = phase.get("measure", "")
	if phase["name"] == "待機" and _phase_time > 0.5 and feet.size() == 2:
		_h0_samples.append(feet[0].y)
		_h0_samples.append(feet[1].y)
	if measure in ["walk", "run"]:
		var target: float = phase["speed"]
		if _phase_time <= delta and speed >= target * 0.5:
			_delay50 = -2.0 # 開始時点で到達済み。応答として測らない
		if _delay50 == -1.0 and speed >= target * 0.5:
			_delay50 = _phase_time
		if _delay90 < 0.0 and speed >= target * 0.9:
			_delay90 = _phase_time
		if _steady_start_time < 0.0 and _phase_time >= 1.0:
			_steady_start_time = _phase_time
			_steady_start_pos = _character.global_position
		if _phase_time > 1.0 and _h0 >= 0.0 and _character.is_on_floor() \
				and absf(speed - target) <= target * 0.05 \
				and feet.size() == 2 and _prev_feet.size() == 2 and delta > 0.0:
			for i in 2:
				var v: Vector3 = (feet[i] - _prev_feet[i]) / delta
				if feet[i].y <= _h0 + 0.03:
					_slip_samples.append(Vector2(v.x, v.z).length())
	if phase["name"] == "減速停止" and _stop_done_time < 0.0:
		if speed < 0.05:
			_stop_still_time += delta
			if _stop_still_time >= 0.25:
				_stop_done_time = _phase_time - 0.25
				_stop_done_pos = _character.global_position
		else:
			_stop_still_time = 0.0
	if _turn_target != Vector3.ZERO and _turn_done_time < 0.0:
		var forward := _character.global_transform.basis.z
		forward.y = 0.0
		if forward.normalized().angle_to(_turn_target) < deg_to_rad(10.0):
			_turn_done_time = _phase_time
	_prev_feet = feet


func _record_eval(phase: Dictionary) -> void:
	if _preview or _gallery:
		return
	if phase["name"] == "待機" and _h0 < 0.0 and not _h0_samples.is_empty():
		_h0 = _median(_h0_samples)
		_eval["h0_m"] = snappedf(_h0, 0.001)
		return
	var measure: String = phase.get("measure", "")
	if measure in ["walk", "run"]:
		var target: float = phase["speed"]
		var steady_time := _phase_time - _steady_start_time
		var actual := Vector2(
			_character.global_position.x - _steady_start_pos.x,
			_character.global_position.z - _steady_start_pos.z).length() / steady_time
		var entry := {
			"target_speed_mps": target,
			"actual_speed_mps": snappedf(actual, 0.001),
			"speed_error_pct": snappedf((actual - target) / target * 100.0, 0.1),
			"response_t50_s": snappedf(_delay50, 0.001) if _delay50 >= 0.0 else null,
			"response_t90_s": snappedf(_delay90, 0.001) if _delay90 >= 0.0 else null,
			"slip_samples": _slip_samples.size(),
		}
		if _slip_samples.size() >= 100:
			var sorted := _slip_samples.duplicate()
			sorted.sort()
			entry["slip_median_mps"] = snappedf(sorted[sorted.size() / 2], 0.001)
			entry["slip_p90_mps"] = snappedf(sorted[int(sorted.size() * 0.9)], 0.001)
			entry["slip_ratio"] = snappedf(sorted[sorted.size() / 2] / actual, 0.001)
		_eval[measure] = entry
	elif phase["name"] == "減速停止":
		if _stop_done_time >= 0.0:
			_eval["stop_from_run"] = {
				"time_s": snappedf(_stop_done_time, 0.001),
				"distance_m": snappedf(Vector2(
					_stop_done_pos.x - _stop_start_pos.x,
					_stop_done_pos.z - _stop_start_pos.z).length(), 0.001),
			}
		else:
			_eval["stop_from_run"] = null
	elif phase["name"] == "90度転換":
		_eval["turn90_s"] = snappedf(_turn_done_time, 0.001) \
			if _turn_done_time >= 0.0 else null
	elif phase["name"] == "180度転換":
		_eval["turn180_s"] = snappedf(_turn_done_time, 0.001) \
			if _turn_done_time >= 0.0 else null


func _finish_scenario() -> void:
	_metrics["total_seconds"] = snappedf(_elapsed, 0.01)
	if not _gallery:
		print("KAYKIT_REPLAY_SUMMARY ", JSON.stringify(_metrics))
	if not _preview and not _gallery:
		_eval["implementation"] = "godot-kaykit"
		print("EVAL_SUMMARY ", JSON.stringify(_eval))
	get_tree().quit(0)
