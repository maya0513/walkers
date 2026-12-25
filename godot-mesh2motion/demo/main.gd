extends Node3D
## 評価コース兼デモ。docs/evaluation.mdの共通シナリオを入力再生でき、
## 通常起動ではWASDで操作できる。計測は補助で、最終判定は録画を目で見る。
##
## 操作: WASD/矢印=移動、Shift=走行、Space=ジャンプ、F=向き固定の切替、
## C=しゃがみ、E=椅子・箱・押す対象への操作、Tab=日常・拡張動作の再生、
## I=足IKの切替、U=階段の踏面配置の切替、T=方向転換方式の切替、
## 右ドラッグ=視点、ホイール=距離、
## R=初期位置。
## 引数: --replay で入力再生と計測、--preview で録画用シナリオ、
## --gallery で日常動作シーケンスの録画用シナリオ、
## --camera=side|front|diag で録画カメラの方向、
## --foot-ik=off|position|full で足IKのモード、
## --stair-foot-surface=ramp|tread で階段の足IKの地面（斜面/踏面）、
## --stairs-down で階段を下る撮影用シナリオ、
## --turn=off|phase|decouple|lock|step|combined で方向転換の方式。

const CharacterScene := preload("res://character/character.tscn")
const CharacterScript := preload("res://character/character.gd")

var character: CharacterBody3D
var camera: Camera3D
var hud: Label
var cam_yaw := 0.6
var cam_pitch := 0.35
var cam_distance := 5.0
var gallery_index := -1
var gallery_clips: Array[String] = []

var mode := "play"  # play / replay / preview
var preview_camera := "side"
var foot_ik_arg := ""  # off / position / full。空ならキャラクターの既定
var turn_arg := ""  # off / phase / decouple / lock / step / combined
var stair_arg := ""  # ramp / tread。空ならキャラクターの既定
var stairs_down := false  # 階段を下る撮影用シナリオ
var idle_turn := false  # 静止したまま向きだけ変える撮影用シナリオ
var gallery_seq := false  # 日常動作シーケンスの撮影用シナリオ
# 日常動作の小道具。椅子のアンカーは座る位置の足の原点で、座面中心は
# 向きと反対へ約0.33mずれる（クリップの骨盤移動に合わせた配置）。
const CHAIR_ANCHOR := Vector3(4, 0, -5.67)
const CHAIR_YAW := 0.0  # 座ると+Yではなく+Zを向く
const CARRY_ANCHOR := Vector3(-4, 0, -5.9)
const PUSH_ANCHOR := Vector3(-8, 0, -6.9)
var carry_ground_box: MeshInstance3D
var push_crate: MeshInstance3D
var gallery_label: Label3D
var capture_dir := ""
var capture_count := 0
var physics_ticks := 0
var capturing := false
var capture_viewport: SubViewport
var capture_camera: Camera3D
var timeline: Array = []
var timeline_time := 0.0
var timeline_index := -1
var phase_name := ""
var metrics := {}
# docs/evaluation.mdの共通定義による計測
var _eval := {}
var _prev_feet: Array[Vector3] = []
var _slip_samples: Array[float] = []
var _h0_samples: Array[float] = []
var _h0 := -1.0
var _phase_start_pos := Vector3.ZERO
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
# 足IK試行の補助計測（坂・階段での足裏と地面の距離・角度誤差）
var _ground_errors: Array[float] = []
var _sole_angle_errors: Array[float] = []
# 方向転換試行の補助計測。転換区間で接地している足について、接地が
# 続く区間ごとに足の向き（足首→つま先）の回転量の積分と水平移動経路を
# 集める。共通定義の指標ではなく、転換方式の前後比較専用。
var _turn_segments: Array = []  # {yaw_deg, path_m} の配列
var _seg_yaw := [0.0, 0.0]
var _seg_path := [0.0, 0.0]
var _seg_frames := [0, 0]
var _prev_foot_yaw := [0.0, 0.0]
var _prev_contact := [false, false]
var _pelvis_foot_diff_max := 0.0


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--replay":
			mode = "replay"
		elif arg == "--preview":
			mode = "preview"
		elif arg.begins_with("--capture="):
			capture_dir = arg.trim_prefix("--capture=")
			mode = "preview"
		elif arg.begins_with("--camera="):
			preview_camera = arg.trim_prefix("--camera=")
		elif arg.begins_with("--foot-ik="):
			foot_ik_arg = arg.trim_prefix("--foot-ik=")
		elif arg.begins_with("--turn="):
			turn_arg = arg.trim_prefix("--turn=")
		elif arg.begins_with("--stair-foot-surface="):
			stair_arg = arg.trim_prefix("--stair-foot-surface=")
		elif arg == "--stairs-down":
			stairs_down = true
			mode = "preview"
		elif arg == "--gallery":
			gallery_seq = true
			mode = "preview"
		elif arg == "--idle-turn":
			idle_turn = true
			mode = "preview"
	_build_course()
	character = CharacterScene.instantiate()
	add_child(character)
	match foot_ik_arg:
		"off":
			character.foot_ik_mode = CharacterScript.FootIKMode.OFF
		"position":
			character.foot_ik_mode = CharacterScript.FootIKMode.POSITION
		"full":
			character.foot_ik_mode = CharacterScript.FootIKMode.FULL
	match stair_arg:
		"ramp":
			character.stair_tread_ik = false
		"tread":
			character.stair_tread_ik = true
	match turn_arg:
		"off":
			character.turn_mode = CharacterScript.TurnMode.OFF
		"phase":
			character.turn_mode = CharacterScript.TurnMode.PHASE
		"decouple":
			character.turn_mode = CharacterScript.TurnMode.DECOUPLE
		"lock":
			character.turn_mode = CharacterScript.TurnMode.LOCK
		"step":
			character.turn_mode = CharacterScript.TurnMode.STEP
		"combined":
			character.turn_mode = CharacterScript.TurnMode.COMBINED
	character.carry_changed.connect(func(carrying: bool) -> void:
		carry_ground_box.visible = not carrying)
	camera = Camera3D.new()
	camera.fov = 50.0
	add_child(camera)
	hud = Label.new()
	hud.position = Vector2(16, 12)
	hud.add_theme_font_size_override("font_size", 20)
	add_child(hud)
	var metadata = JSON.parse_string(
		FileAccess.get_file_as_string("res://assets/metadata.json"))
	for clip in metadata["clips"]:
		if clip["use"] == "ギャラリー":
			gallery_clips.append(clip["file"].trim_suffix(".glb").replace("-", "_"))
	if capture_dir != "":
		Engine.max_physics_steps_per_frame = 2
		capture_viewport = SubViewport.new()
		capture_viewport.size = Vector2i(960, 540)
		capture_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(capture_viewport)
		capture_viewport.world_3d = get_world_3d()
		capture_camera = Camera3D.new()
		capture_camera.fov = 50.0
		capture_viewport.add_child(capture_camera)
	if mode != "play":
		_build_timeline()
	hud.visible = mode != "preview"
	if gallery_seq:
		# ギャラリー録画には動作名ラベルを表示する（docs/evaluation.md）。
		gallery_label = Label3D.new()
		gallery_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		gallery_label.font_size = 64
		gallery_label.pixel_size = 0.005
		gallery_label.modulate = Color(1, 1, 1)
		gallery_label.outline_size = 12
		gallery_label.outline_modulate = Color(0, 0, 0, 0.8)
		add_child(gallery_label)
	_update_hud()


func _material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	return mat


func _add_box(pos: Vector3, size: Vector3, color: Color,
		rotation_x := 0.0, collide := true) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	box.material = _material(color)
	mesh.mesh = box
	mesh.position = pos
	mesh.rotation.x = rotation_x
	add_child(mesh)
	if collide:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var shape_box := BoxShape3D.new()
		shape_box.size = size
		shape.shape = shape_box
		body.add_child(shape)
		body.position = pos
		body.rotation.x = rotation_x
		add_child(body)


func _build_course() -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.55, 0.65, 0.75)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.7, 0.72, 0.75)
	environment.ambient_light_energy = 0.8
	env.environment = environment
	add_child(env)

	_add_box(Vector3(0, -0.5, -20), Vector3(60, 1, 90), Color(0.45, 0.5, 0.45))
	# 距離の目印（1m間隔の薄い線、5mごとに濃く）
	for i in range(-30, 31):
		var color := Color(0.3, 0.32, 0.3) if i % 5 == 0 else Color(0.52, 0.56, 0.52)
		_add_box(Vector3(0, 0.005, i), Vector3(20, 0.01, 0.05), color, 0.0, false)
	# 坂（x=10のレーン、-Z方向へ登る15度）
	_add_box(Vector3(10, 0.65, -8), Vector3(4, 0.3, 6), Color(0.6, 0.55, 0.45),
			deg_to_rad(15.0))
	_add_box(Vector3(10, 1.45, -13.5), Vector3(4, 0.3, 5), Color(0.6, 0.55, 0.45))
	# 階段（見た目は段、当たり判定は斜面）。踏面プローブは見た目と
	# 同じ定義から生成し、レイ専用レイヤー2に置く。キャラクターの
	# 衝突マスクはレイヤー1だけなので、移動には影響しない。
	for i in 6:
		var step_pos := Vector3(16, 0.09 + i * 0.18, -5.0 - i * 0.32)
		var step_size := Vector3(3, 0.18, 0.32)
		_add_box(step_pos, step_size, Color(0.55, 0.5, 0.5), 0.0, false)
		var tread_body := StaticBody3D.new()
		tread_body.collision_layer = 2
		tread_body.collision_mask = 0
		var tread_shape := CollisionShape3D.new()
		var tread_box := BoxShape3D.new()
		tread_box.size = step_size
		tread_shape.shape = tread_box
		tread_body.add_child(tread_shape)
		tread_body.position = step_pos
		add_child(tread_body)
	_add_box(Vector3(16, 0.45, -5.8), Vector3(3, 0.2, 2.6), Color(0.55, 0.5, 0.5),
			deg_to_rad(24.0))
	_add_box(Vector3(16, 0.93, -8.5), Vector3(3, 0.2, 3), Color(0.55, 0.5, 0.5))
	# 壁
	_add_box(Vector3(-6, 1.0, -10), Vector3(4, 2, 0.3), Color(0.65, 0.45, 0.4))
	# 椅子（座面高0.45m、背もたれは-Z側。座ると+Zを向く）。
	# 着座時にカプセルが座面と重なるため、椅子は見た目だけにする。
	_add_box(Vector3(4, 0.225, -6.0), Vector3(0.55, 0.45, 0.5),
			Color(0.5, 0.4, 0.3), 0.0, false)
	_add_box(Vector3(4, 0.75, -6.28), Vector3(0.55, 1.0, 0.08),
			Color(0.5, 0.4, 0.3), 0.0, false)
	# 運搬用の台と箱（箱は台の上、拾うと消えて手元の箱に替わる）
	_add_box(Vector3(-4, 0.4, -6.6), Vector3(1.0, 0.8, 0.6),
			Color(0.45, 0.45, 0.5))
	carry_ground_box = MeshInstance3D.new()
	var carry_mesh := BoxMesh.new()
	carry_mesh.size = Vector3(0.42, 0.32, 0.28)
	carry_mesh.material = _material(Color(0.65, 0.5, 0.35))
	carry_ground_box.mesh = carry_mesh
	carry_ground_box.position = Vector3(-4, 0.96, -6.6)
	add_child(carry_ground_box)
	# 押す対象の木箱（回転しない運動学的な箱としてデモ側が動かす）
	push_crate = MeshInstance3D.new()
	var crate_mesh := BoxMesh.new()
	crate_mesh.size = Vector3(1, 1, 1)
	crate_mesh.material = _material(Color(0.55, 0.45, 0.3))
	push_crate.mesh = crate_mesh
	push_crate.position = Vector3(-8, 0.5, -8.0)
	add_child(push_crate)


func _update_hud() -> void:
	if mode != "play":
		hud.text = phase_name
		if gallery_label:
			gallery_label.text = phase_name
		return
	hud.text = "WASD 移動 / Shift 走行 / Space ジャンプ / F 向き固定 / C しゃがみ / E 操作 / Tab 日常・拡張動作 / I 足IK / T 転換方式 / R 初期位置"
	hud.text += "\n足IK: " + ["off", "position", "full"][character.foot_ik_mode]
	hud.text += " / 階段の地面: " + ("踏面" if character.stair_tread_ik else "斜面")
	hud.text += " / 転換: " + ["off", "phase", "decouple", "lock", "step",
			"combined"][character.turn_mode]
	if character.heading_fixed:
		hud.text += "\n向き固定モード"
	var posture_names := ["通常", "しゃがみ", "運搬", "押す", "着座"]
	hud.text += "\n姿勢: " + posture_names[character.posture]


func _unhandled_input(event: InputEvent) -> void:
	if mode != "play":
		return
	if event is InputEventMouseMotion and Input.is_mouse_button_pressed(MOUSE_BUTTON_RIGHT):
		cam_yaw -= event.relative.x * 0.005
		cam_pitch = clampf(cam_pitch + event.relative.y * 0.005, 0.05, 1.2)
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			cam_distance = maxf(2.0, cam_distance - 0.5)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			cam_distance = minf(12.0, cam_distance + 0.5)
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_SPACE:
				character.jump()
			KEY_C:
				if character.posture == CharacterScript.Posture.CROUCH:
					character.set_crouch(false)
				else:
					character.set_crouch(true)
				_update_hud()
			KEY_E:
				_interact()
				_update_hud()
			KEY_F:
				character.heading_fixed = not character.heading_fixed
				character.fixed_facing = -camera.global_transform.basis.z
				character.fixed_facing.y = 0
				character.fixed_facing = character.fixed_facing.normalized()
			KEY_TAB:
				if character.posture != CharacterScript.Posture.STAND:
					return
				gallery_index = (gallery_index + 1) % gallery_clips.size()
				character.play_single(gallery_clips[gallery_index])
				hud.text = gallery_clips[gallery_index]
			KEY_I:
				character.foot_ik_mode = (character.foot_ik_mode + 1) % 3
				_update_hud()
			KEY_U:
				character.stair_tread_ik = not character.stair_tread_ik
				_update_hud()
			KEY_T:
				character.turn_mode = (character.turn_mode + 1) % 6
				_update_hud()
			KEY_R:
				character.global_position = Vector3.ZERO
				character.velocity = Vector3.ZERO
				push_crate.position = Vector3(-8, 0.5, -8.0)


# 近くの小道具に対する操作。椅子はアンカー近傍、箱は台の前、
# 木箱は押す位置にいるときだけ受け付ける。自動接近はしない。
func _interact() -> void:
	var pos := character.global_position
	match character.posture:
		CharacterScript.Posture.SEATED:
			character.stand_up()
		CharacterScript.Posture.CARRY:
			character.drop_carry()
		CharacterScript.Posture.PUSH:
			character.stop_push()
		CharacterScript.Posture.STAND:
			if pos.distance_to(CHAIR_ANCHOR) < 0.8:
				character.sit_down(CHAIR_ANCHOR, CHAIR_YAW)
			elif pos.distance_to(CARRY_ANCHOR) < 0.8:
				character.set_facing(Vector3(0, 0, -1))
				character.start_carry()
			elif pos.distance_to(PUSH_ANCHOR) < 0.8:
				character.set_facing(Vector3(0, 0, -1))
				character.start_push()


func _play_input() -> void:
	var input := Vector2.ZERO
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
		input.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
		input.y += 1
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
		input.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
		input.x += 1
	var forward := -camera.global_transform.basis.z
	forward.y = 0
	forward = forward.normalized()
	var right := camera.global_transform.basis.x
	right.y = 0
	right = right.normalized()
	character.move_direction = (right * input.x - forward * input.y)
	var running := Input.is_key_pressed(KEY_SHIFT)
	if character.heading_fixed:
		character.target_speed = CharacterScript.BACK_SPEED if input.y > 0 \
				else CharacterScript.WALK_SPEED
		if input.x != 0 and input.y == 0:
			character.target_speed = CharacterScript.STRAFE_SPEED
	else:
		character.target_speed = CharacterScript.RUN_SPEED if running \
				else CharacterScript.WALK_SPEED


func _phase(duration: float, name: String, action: Callable) -> void:
	timeline.append({"duration": duration, "name": name, "action": action})


func _move(dir: Vector3, speed: float, fixed := false) -> void:
	character.heading_fixed = fixed
	if fixed:
		character.fixed_facing = Vector3(0, 0, -1)
	character.move_direction = dir
	character.target_speed = speed


func _teleport(pos: Vector3) -> void:
	character.global_position = pos
	character.velocity = Vector3.ZERO
	character.move_direction = Vector3.ZERO


func _build_timeline() -> void:
	var walk: float = CharacterScript.WALK_SPEED
	var run: float = CharacterScript.RUN_SPEED
	if mode == "preview" and idle_turn:
		# 静止転換の確認用。向き固定で目標の向きだけを変える。
		_phase(1.0, "待機", func() -> void:
			character.heading_fixed = true
			character.fixed_facing = Vector3(0, 0, -1)
			_move(Vector3.ZERO, 0, true))
		_phase(2.0, "静止90度転換", func() -> void:
			character.fixed_facing = Vector3(1, 0, 0))
		_phase(2.5, "静止180度転換", func() -> void:
			character.fixed_facing = Vector3(-1, 0, 0))
		_phase(1.0, "待機", func() -> void: character.move_direction = Vector3.ZERO)
		return
	if mode == "preview" and stairs_down:
		# 階段を下る確認用。台の上から+Z方向へ歩いて下り、平地へ出る。
		_phase(0.5, "台へ移動", func() -> void:
			_teleport(Vector3(16, 1.03, -8.2))
			character.set_facing(Vector3(0, 0, 1))
			_move(Vector3.ZERO, 0))
		_phase(4.5, "階段を下る", func() -> void:
			_move(Vector3(0, 0, 1), walk))
		_phase(1.0, "待機", func() -> void: _move(Vector3.ZERO, 0))
		return
	if mode == "preview" and gallery_seq:
		_build_daily_timeline()
		return
	if mode == "preview":
		# 代表カット用。待機、歩行、走行、停止、90度方向転換、坂、階段。
		_phase(1.0, "待機", func() -> void: _move(Vector3.ZERO, 0))
		_phase(3.0, "歩行", func() -> void: _move(Vector3(0, 0, -1), walk))
		_phase(3.0, "走行", func() -> void: _move(Vector3(0, 0, -1), run))
		_phase(1.5, "停止", func() -> void: _move(Vector3.ZERO, 0))
		_phase(1.5, "転換前進", func() -> void: _move(Vector3(0, 0, -1), walk))
		_phase(2.5, "90度転換", func() -> void: _move(Vector3(1, 0, 0), walk))
		_phase(3.0, "坂", func() -> void:
			_teleport(Vector3(10, 0, -4.5))
			_move(Vector3(0, 0, -1), walk))
		_phase(3.0, "階段", func() -> void:
			_teleport(Vector3(16, 0, -3.8))
			_move(Vector3(0, 0, -1), walk))
		_phase(1.0, "待機", func() -> void: _move(Vector3.ZERO, 0))
		return
	# docs/evaluation.mdの共通シナリオ
	_phase(5.0, "待機", func() -> void: _move(Vector3.ZERO, 0))
	_phase(6.0, "歩行", func() -> void: _move(Vector3(0, 0, -1), walk))
	_phase(6.0, "走行", func() -> void: _move(Vector3(0, 0, -1), run))
	_phase(2.0, "減速停止", func() -> void: _move(Vector3.ZERO, 0))
	_phase(2.0, "方向転換90度", func() -> void: _move(Vector3(1, 0, 0), walk))
	_phase(2.0, "方向転換180度", func() -> void: _move(Vector3(-1, 0, 0), walk))
	_phase(1.0, "停止", func() -> void: _move(Vector3.ZERO, 0))
	_phase(2.0, "後退（向き固定）", func() -> void: _move(Vector3(0, 0, 1),
			CharacterScript.BACK_SPEED, true))
	_phase(2.0, "横移動左（向き固定）", func() -> void: _move(Vector3(-1, 0, 0),
			CharacterScript.STRAFE_SPEED, true))
	_phase(2.0, "横移動右（向き固定）", func() -> void: _move(Vector3(1, 0, 0),
			CharacterScript.STRAFE_SPEED, true))
	_phase(0.5, "坂へ移動", func() -> void: _teleport(Vector3(10, 0, -4.5)))
	_phase(4.0, "坂と段差", func() -> void: _move(Vector3(0, 0, -1), walk))
	_phase(0.5, "階段へ移動", func() -> void: _teleport(Vector3(16, 0, -3.8)))
	_phase(4.0, "階段", func() -> void: _move(Vector3(0, 0, -1), walk))
	_phase(0.5, "平地へ移動", func() -> void: _teleport(Vector3(0, 0, 0)))
	_phase(1.0, "ジャンプ", func() -> void:
		_move(Vector3(0, 0, -1), walk)
		character.jump())
	_phase(2.0, "着地と停止", func() -> void: _move(Vector3.ZERO, 0))
	_build_daily_timeline()


# 日常動作の状態シーケンス。入力再生とギャラリー録画で共用する。
func _build_daily_timeline() -> void:
	_phase(0.5, "平地へ移動", func() -> void:
		_teleport(Vector3(0, 0, 0))
		character.set_facing(Vector3(0, 0, -1))
		_move(Vector3.ZERO, 0))
	_phase(3.0, "しゃがみ移動", func() -> void:
		character.set_crouch(true)
		_move(Vector3(0, 0, -1), CharacterScript.CROUCH_SPEED))
	_phase(1.0, "しゃがみ解除", func() -> void:
		character.set_crouch(false)
		_move(Vector3.ZERO, 0))
	_phase(0.5, "台へ移動", func() -> void:
		_teleport(CARRY_ANCHOR)
		character.set_facing(Vector3(0, 0, -1))
		_move(Vector3.ZERO, 0))
	_phase(1.5, "拾う", func() -> void: character.start_carry())
	_phase(4.0, "運搬歩行", func() -> void:
		_move(Vector3(0, 0, 1), CharacterScript.CARRY_SPEED))
	_phase(1.0, "運搬停止", func() -> void: _move(Vector3.ZERO, 0))
	_phase(1.5, "置く", func() -> void: character.drop_carry())
	_phase(0.5, "椅子へ移動", func() -> void:
		_teleport(Vector3(4, 0, -4.2))
		character.set_facing(Vector3(0, 0, -1))
		_move(Vector3.ZERO, 0))
	_phase(1.55, "椅子へ歩行", func() -> void:
		_move(Vector3(0, 0, -1), CharacterScript.WALK_SPEED))
	_phase(1.5, "椅子の前で転換", func() -> void:
		_move(Vector3.ZERO, 0, true)
		character.fixed_facing = Vector3(0, 0, 1))
	_phase(2.2, "座る", func() -> void:
		character.heading_fixed = false
		_move(Vector3.ZERO, 0)
		character.sit_down(CHAIR_ANCHOR, CHAIR_YAW))
	_phase(2.5, "座って話す", func() -> void:
		character.set_seated_talking(true))
	_phase(2.0, "立つ", func() -> void: character.stand_up())
	_phase(0.5, "木箱へ移動", func() -> void:
		_teleport(PUSH_ANCHOR)
		character.set_facing(Vector3(0, 0, -1))
		_move(Vector3.ZERO, 0))
	_phase(0.5, "押す構え", func() -> void: character.start_push())
	_phase(5.0, "押す", func() -> void:
		_move(Vector3(0, 0, -1), CharacterScript.PUSH_SPEED))
	_phase(1.0, "押す解除", func() -> void:
		character.stop_push()
		_move(Vector3.ZERO, 0))
	_phase(3.0, "話す待機", func() -> void:
		character.play_single("idle_talking"))


func _run_timeline(delta: float) -> void:
	_elapsed += delta
	timeline_time += delta
	if timeline_index < 0 or timeline_time >= timeline[timeline_index]["duration"]:
		if timeline_index >= 0:
			_record_phase()
		timeline_index += 1
		timeline_time = 0.0
		if timeline_index >= timeline.size():
			_finish()
			return
		phase_name = timeline[timeline_index]["name"]
		_phase_start_pos = character.global_position
		_slip_samples.clear()
		_ground_errors.clear()
		_sole_angle_errors.clear()
		_prev_feet.clear()
		_steady_start_time = -1.0
		_delay50 = -1.0
		_delay90 = -1.0
		_stop_start_pos = character.global_position
		_stop_still_time = 0.0
		_stop_done_time = -1.0
		_turn_done_time = -1.0
		_turn_target = Vector3.ZERO
		_turn_segments.clear()
		_seg_yaw = [0.0, 0.0]
		_seg_path = [0.0, 0.0]
		_seg_frames = [0, 0]
		_prev_contact = [false, false]
		_pelvis_foot_diff_max = 0.0
		if phase_name == "方向転換90度":
			_turn_target = Vector3(1, 0, 0)
		elif phase_name == "方向転換180度":
			_turn_target = Vector3(-1, 0, 0)
		timeline[timeline_index]["action"].call()
		_update_hud()
	_measure_slip(delta)


func _median(values: Array[float]) -> float:
	if values.is_empty():
		return -1.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() / 2]


func _measure_slip(delta: float) -> void:
	var feet: Array[Vector3] = character.foot_world_positions()
	var speed := Vector2(character.velocity.x, character.velocity.z).length()
	if phase_name == "待機" and timeline_time > 0.5 and feet.size() == 2:
		_h0_samples.append(feet[0].y)
		_h0_samples.append(feet[1].y)
	if phase_name in ["歩行", "走行"]:
		var target: float = CharacterScript.WALK_SPEED if phase_name == "歩行" \
			else CharacterScript.RUN_SPEED
		if timeline_time <= delta and speed >= target * 0.5:
			_delay50 = -2.0 # 開始時点で到達済み。応答として測らない
		if _delay50 == -1.0 and speed >= target * 0.5:
			_delay50 = timeline_time
		if _delay90 < 0.0 and speed >= target * 0.9:
			_delay90 = timeline_time
		if _steady_start_time < 0.0 and timeline_time >= 1.0:
			_steady_start_time = timeline_time
			_steady_start_pos = character.global_position
		if timeline_time > 1.0 and _h0 >= 0.0 and character.is_on_floor() \
				and absf(speed - target) <= target * 0.05 \
				and feet.size() == 2 and _prev_feet.size() == 2 and delta > 0.0:
			for i in 2:
				var v: Vector3 = (feet[i] - _prev_feet[i]) / delta
				if feet[i].y <= _h0 + 0.03:
					_slip_samples.append(Vector2(v.x, v.z).length())
	if phase_name == "減速停止" and _stop_done_time < 0.0:
		if speed < 0.05:
			_stop_still_time += delta
			if _stop_still_time >= 0.25:
				_stop_done_time = timeline_time - 0.25
				_stop_done_pos = character.global_position
		else:
			_stop_still_time = 0.0
	if phase_name in ["坂と段差", "階段"] and timeline_time > 0.5 \
			and character.is_on_floor():
		_measure_ground(feet)
	if _turn_target != Vector3.ZERO:
		var forward: Vector3 = character.get_node("Visual").global_transform.basis.z
		forward.y = 0.0
		forward = forward.normalized()
		if _turn_done_time < 0.0 \
				and forward.angle_to(_turn_target) < deg_to_rad(10.0):
			_turn_done_time = timeline_time
		# 補助計測は転換完了直後まで。完了後の直進歩行は数えない。
		if _turn_done_time < 0.0 or timeline_time <= _turn_done_time + 0.2:
			_measure_turn(feet, forward, delta)
	_prev_feet = feet


# 転換区間の補助計測。接地判定は足滑りと同じ高さ基準を使う。
func _measure_turn(feet: Array[Vector3], forward: Vector3,
		delta: float) -> void:
	if _h0 < 0.0 or feet.size() != 2:
		return
	var balls: Array[Vector3] = character.ball_world_positions()
	var visual_yaw := atan2(forward.x, forward.z)
	for i in 2:
		var dir := balls[i] - feet[i]
		var foot_yaw := atan2(dir.x, dir.z)
		# 高さだけでは遊脚の低空通過を接地と誤るため、足の水平速度も
		# 見る。接地足はほぼ静止し、遊脚は体の2倍程度の速さで振れる。
		var foot_speed := 0.0
		if _prev_feet.size() == 2 and delta > 0.0:
			foot_speed = Vector2(feet[i].x - _prev_feet[i].x,
					feet[i].z - _prev_feet[i].z).length() / delta
		var contact: bool = character.is_on_floor() \
				and feet[i].y <= _h0 + 0.015 and foot_speed < 1.2
		if contact:
			_pelvis_foot_diff_max = maxf(_pelvis_foot_diff_max,
					absf(angle_difference(visual_yaw, foot_yaw)))
			if _prev_contact[i] and _prev_feet.size() == 2:
				_seg_yaw[i] += absf(angle_difference(foot_yaw,
						_prev_foot_yaw[i]))
				_seg_path[i] += Vector2(feet[i].x - _prev_feet[i].x,
						feet[i].z - _prev_feet[i].z).length()
			_seg_frames[i] += 1
		elif _prev_contact[i]:
			_close_turn_segment(i)
		_prev_contact[i] = contact
		_prev_foot_yaw[i] = foot_yaw


func _close_turn_segment(i: int) -> void:
	if _seg_frames[i] >= 3:
		_turn_segments.append({
			"yaw_deg": rad_to_deg(_seg_yaw[i]),
			"path_m": _seg_path[i],
		})
	_seg_yaw[i] = 0.0
	_seg_path[i] = 0.0
	_seg_frames[i] = 0


# 足IK試行の補助計測。接地らしい足について、足首高さと地面の距離誤差と、
# 足裏法線が地面法線からずれる角度を集める。共通定義の指標ではなく、
# 足IKの前後比較専用。階段の地面は踏面形状（レイ専用レイヤー）を
# 指すため、斜面で合わせる条件と踏面で合わせる条件を同じ基準で
# 比べられる。坂では踏面形状がないため斜面そのものを指す。
func _measure_ground(feet: Array[Vector3]) -> void:
	var sole_normals: Array[Vector3] = character.sole_world_normals()
	var space := get_world_3d().direct_space_state
	for i in 2:
		var query := PhysicsRayQueryParameters3D.create(
				feet[i] + Vector3.UP * 0.4, feet[i] - Vector3.UP * 0.6)
		query.exclude = [character.get_rid()]
		var hit := space.intersect_ray(query)
		if hit.is_empty():
			continue
		var error: float = feet[i].y - (hit["position"].y + 0.098)
		if absf(error) > 0.06:
			continue  # 遊脚は数えない
		_ground_errors.append(error)
		var angle := rad_to_deg(sole_normals[i].angle_to(hit["normal"]))
		_sole_angle_errors.append(angle)


func _percentile(values: Array[float], ratio: float) -> float:
	if values.is_empty():
		return -1.0
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[mini(int(sorted.size() * ratio), sorted.size() - 1)]


func _record_phase() -> void:
	if phase_name.ends_with("へ移動"):
		return
	metrics[phase_name] = {
		"distance_m": snappedf(
			(character.global_position - _phase_start_pos).length(), 0.01),
		"end_position": [snappedf(character.global_position.x, 0.01),
			snappedf(character.global_position.y, 0.01),
			snappedf(character.global_position.z, 0.01)],
	}
	if mode != "replay":
		return
	if phase_name == "待機" and _h0 < 0.0 and not _h0_samples.is_empty():
		_h0 = _median(_h0_samples)
		_eval["h0_m"] = snappedf(_h0, 0.001)
	elif phase_name in ["歩行", "走行"]:
		var key := "walk" if phase_name == "歩行" else "run"
		var target: float = CharacterScript.WALK_SPEED if key == "walk" \
			else CharacterScript.RUN_SPEED
		var steady_time := timeline_time - _steady_start_time
		var actual := Vector2(
			character.global_position.x - _steady_start_pos.x,
			character.global_position.z - _steady_start_pos.z).length() / steady_time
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
		_eval[key] = entry
	elif phase_name == "減速停止":
		if _stop_done_time >= 0.0:
			_eval["stop_from_run"] = {
				"time_s": snappedf(_stop_done_time, 0.001),
				"distance_m": snappedf(Vector2(
					_stop_done_pos.x - _stop_start_pos.x,
					_stop_done_pos.z - _stop_start_pos.z).length(), 0.001),
			}
		else:
			_eval["stop_from_run"] = null
	elif phase_name in ["方向転換90度", "方向転換180度"]:
		var key := "turn90_s" if phase_name == "方向転換90度" else "turn180_s"
		_eval[key] = snappedf(_turn_done_time, 0.001) \
			if _turn_done_time >= 0.0 else null
		for i in 2:
			if _prev_contact[i]:
				_close_turn_segment(i)
		if not _eval.has("turn_aux"):
			_eval["turn_aux"] = {}
		var yaws: Array[float] = []
		var paths: Array[float] = []
		for segment in _turn_segments:
			yaws.append(segment["yaw_deg"])
			paths.append(segment["path_m"])
		_eval["turn_aux"]["90" if key == "turn90_s" else "180"] = {
			"segments": _turn_segments.size(),
			"contact_yaw_median_deg": snappedf(_median(yaws), 0.1),
			"contact_yaw_max_deg": snappedf(yaws.max() if not yaws.is_empty() \
					else -1.0, 0.1),
			"contact_path_median_m": snappedf(_median(paths), 0.001),
			"pelvis_foot_diff_max_deg": snappedf(
					rad_to_deg(_pelvis_foot_diff_max), 0.1),
		}
	elif phase_name in ["坂と段差", "階段"]:
		var key := "slope" if phase_name == "坂と段差" else "stairs"
		if not _eval.has("foot_ik"):
			_eval["foot_ik"] = {}
		_eval["foot_ik"][key] = {
			"samples": _ground_errors.size(),
			"ground_error_median_m": snappedf(_median(_ground_errors), 0.001),
			"ground_error_abs_p90_m": snappedf(
					_percentile(_abs_values(_ground_errors), 0.9), 0.001),
			"sole_angle_median_deg": snappedf(
					_median(_sole_angle_errors), 0.1),
			"sole_angle_p90_deg": snappedf(
					_percentile(_sole_angle_errors, 0.9), 0.1),
		}


func _abs_values(values: Array[float]) -> Array[float]:
	var out: Array[float] = []
	for value in values:
		out.append(absf(value))
	return out


func _finish() -> void:
	if mode == "replay":
		print(JSON.stringify({"implementation": "godot-mesh2motion",
				"phases": metrics}, "  "))
		_eval["implementation"] = "godot-mesh2motion"
		if not _eval.has("foot_ik"):
			_eval["foot_ik"] = {}
		_eval["foot_ik"]["mode"] = ["off", "position", "full"][character.foot_ik_mode]
		_eval["foot_ik"]["stair_surface"] = "tread" \
				if character.stair_tread_ik else "ramp"
		_eval["turn_mode"] = ["off", "phase", "decouple", "lock", "step",
				"combined"][character.turn_mode]
		_eval["daily"] = {
			"crouch_distance_m": metrics.get("しゃがみ移動", {}).get(
					"distance_m"),
			"carry_distance_m": metrics.get("運搬歩行", {}).get(
					"distance_m"),
			"push_distance_m": metrics.get("押す", {}).get("distance_m"),
			"crate_end_z": snappedf(push_crate.position.z, 0.01),
			"final_posture": character.posture,
		}
		print("EVAL_SUMMARY ", JSON.stringify(_eval))
	get_tree().quit()


func _physics_process(delta: float) -> void:
	physics_ticks += 1
	if mode == "play":
		_play_input()
	else:
		_run_timeline(delta)
	# 押している間、木箱はキャラクターと同じだけ進む（回転はしない）。
	if character.posture == CharacterScript.Posture.PUSH:
		var dz := character.velocity.z * delta
		push_crate.position.z = clampf(push_crate.position.z + dz,
				-11.0, -8.0)


func _process(_delta: float) -> void:
	if gallery_label:
		gallery_label.global_position = character.global_position \
				+ Vector3(0, 2.2, 0)
	var target: Vector3 = character.global_position + Vector3(0, 1.1, 0)
	var offset := Vector3.ZERO
	if mode == "preview":
		# docs/evaluation.mdの共通カメラのオフセットに0.7を掛けた局所逸脱。
		# 規約距離では体が画面高さの約35%と小さかったため寄せている（README参照）
		match preview_camera:
			"front":
				offset = Vector3(0, 0.5, -5.5) * 0.7
			"diag":
				offset = Vector3(3.9, 1.3, 3.9) * 0.7
			_:
				offset = Vector3(5.5, 0.5, 0) * 0.7
		camera.global_position = target + offset
	else:
		offset = Vector3(sin(cam_yaw) * cos(cam_pitch), sin(cam_pitch),
				cos(cam_yaw) * cos(cam_pitch)) * cam_distance
		camera.global_position = target + offset
	camera.look_at(target)
	if capture_dir != "" and physics_ticks > capture_count and not capturing:
		capturing = true
		capture_camera.global_transform = camera.global_transform
		RenderingServer.force_draw(false)
		var image := capture_viewport.get_texture().get_image()
		image.save_png("%s/frame%08d.png" % [capture_dir, capture_count])
		capture_count += 1
		capturing = false
