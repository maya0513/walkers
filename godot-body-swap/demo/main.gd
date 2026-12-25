extends Node3D
## 評価コース兼デモ。docs/evaluation.mdの共通シナリオを入力再生でき、
## 通常起動ではWASDで操作できる。計測は補助で、最終判定は録画を目で見る。
##
## 体だけを差し替える実験の評価コース兼デモ。制御・クリップ・定数は
## godot-mesh2motionから移植したものを3体で共通に使う。
##
## 操作: WASD/矢印=移動、Shift=走行、Space=ジャンプ、F=向き固定の切替、
## C=しゃがみ、E=椅子・箱・押す対象への操作、Tab=日常・拡張動作の再生、
## I=足IKの切替、T=方向転換方式の切替、1/2/3=体の切替、
## 右ドラッグ=視点、ホイール=距離、R=初期位置。
## 引数: --replay で入力再生と計測、--preview で録画用シナリオ、
## --gallery で日常動作シーケンスの録画用シナリオ、
## --camera=side|front|diag で録画カメラの方向、
## --body=mesh2motion|rocketbox|mpfb で体、
## --foot-ik=off|position|full で足IKのモード、
## --turn=off|phase|decouple|lock|step|combined で方向転換の方式、
## --secondary で二次モーション（視線・手IK・表情）のシナリオ、
## --secondary-face で表情の近距離シナリオ、
## --secondary=on|off で二次モーションの有効・無効、
## --reaction で反応レイヤー（よろけ・転倒・起き上がり）の衝撃
## シナリオ、--reaction=on|off で反応レイヤーの有効・無効、
## --reaction-mode=anim|ragdoll で案A／案B、
## --reaction-limit=N で衝撃条件数の上限（検査用）、
## --loco-scale=<倍率> で体専用移動速度倍率への計測用上書き、
## --hip-pitch=<度>、--knee-pitch=<度>、--hip-roll=<度>、
## --hip-yaw=<度> で脚オフセット補正への計測用上書き（加算）。
## 反応レイヤーは通常起動と衝撃シナリオでは有効、入力再生と
## 代表カット・ギャラリー録画では既定で無効。
## 二次モーションは通常起動では有効、入力再生と代表カット・
## ギャラリー録画では既定で無効（ベースラインを変えないため）。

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
var body_arg := "mesh2motion"  # mesh2motion / rocketbox / mpfb
var idle_turn := false  # 静止したまま向きだけ変える撮影用シナリオ
var gallery_seq := false  # 日常動作シーケンスの撮影用シナリオ
var secondary_seq := false  # 二次モーションの撮影用シナリオ
var secondary_face := false  # 表情の近距離撮影用シナリオ
var secondary_arg := ""  # on / off。空ならモードごとの既定
var reaction_seq := false  # 反応レイヤーの衝撃シナリオ
var reaction_arg := ""  # on / off。空ならモードごとの既定
var reaction_mode_arg := "ragdoll"  # anim / ragdoll
var reaction_limit := 0  # 0なら全条件
var loco_scale_arg := 1.0  # 体専用倍率への計測用上書き
var leg_offset_arg := Vector4.ZERO  # 脚オフセットへの計測用上書き（度）
var pelvis_scale_arg := Vector2.ONE  # 骨盤位置スケーリングへの計測用上書き
var foot_lock_arg := -1.0  # 接地足水平固定の強さへの計測用上書き
var foot_lock_max_arg := -1.0  # 同・補正量上限（m）への計測用上書き
var _reaction_conditions: Array = []
var _reaction_index := -1
var _reaction_phase := ""  # pre / wait / done
var _reaction_t := 0.0
var _reaction_start_pos := Vector3.ZERO
var _reaction_results: Array = []
var _reaction_wall_start := 0
var _reaction_frames := 0
var gaze_marker: MeshInstance3D
var _sec_hand_err: Array[float] = []
var _sec_hand_pre_err: Array[float] = []
var _sec_gaze_err: Array[float] = []
var _sec_hand_err_by_phase := {}  # 区間名 -> 手誤差の配列
var _push_reach_ratios: Array[float] = []  # 肩→握り目標距離/腕長
var _head_pitch_samples := {}  # idle/walk/run -> 頭ピッチ角（度）
var _ankle_lift_max := 0.0  # 歩行・走行区間の足首持ち上がり最大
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
var capture_stride := 1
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
# 足滑りの原因切り分け用補助計測。共通定義の主指標とは別に、符号付き
# 成分、左右別、高さ帯別、閾値感度、つま先速度、IK適用前の足首速度、
# 骨盤上下動、膝屈曲を集める。採用判定には使わない。
var _diag := {}
var _prev_balls: Array[Vector3] = []
var _prev_anim_feet: Array[Vector3] = []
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
		elif arg.begins_with("--capture-stride="):
			capture_stride = maxi(1, arg.trim_prefix("--capture-stride=").to_int())
		elif arg.begins_with("--camera="):
			preview_camera = arg.trim_prefix("--camera=")
		elif arg.begins_with("--foot-ik="):
			foot_ik_arg = arg.trim_prefix("--foot-ik=")
		elif arg.begins_with("--turn="):
			turn_arg = arg.trim_prefix("--turn=")
		elif arg.begins_with("--body="):
			body_arg = arg.trim_prefix("--body=")
		elif arg == "--gallery":
			gallery_seq = true
			mode = "preview"
		elif arg == "--idle-turn":
			idle_turn = true
			mode = "preview"
		elif arg == "--secondary":
			secondary_seq = true
			mode = "preview"
		elif arg == "--secondary-face":
			secondary_face = true
			mode = "preview"
		elif arg.begins_with("--secondary="):
			secondary_arg = arg.trim_prefix("--secondary=")
		elif arg == "--reaction":
			reaction_seq = true
		elif arg.begins_with("--reaction-mode="):
			reaction_mode_arg = arg.trim_prefix("--reaction-mode=")
		elif arg.begins_with("--reaction-limit="):
			reaction_limit = arg.trim_prefix("--reaction-limit=").to_int()
		elif arg.begins_with("--reaction="):
			reaction_arg = arg.trim_prefix("--reaction=")
		elif arg.begins_with("--loco-scale="):
			loco_scale_arg = arg.trim_prefix("--loco-scale=").to_float()
		elif arg.begins_with("--hip-pitch="):
			leg_offset_arg.x = arg.trim_prefix("--hip-pitch=").to_float()
		elif arg.begins_with("--knee-pitch="):
			leg_offset_arg.y = arg.trim_prefix("--knee-pitch=").to_float()
		elif arg.begins_with("--hip-roll="):
			leg_offset_arg.z = arg.trim_prefix("--hip-roll=").to_float()
		elif arg.begins_with("--hip-yaw="):
			leg_offset_arg.w = arg.trim_prefix("--hip-yaw=").to_float()
		elif arg.begins_with("--pelvis-xz-scale="):
			pelvis_scale_arg.x = arg.trim_prefix("--pelvis-xz-scale=").to_float()
		elif arg.begins_with("--pelvis-y-scale="):
			pelvis_scale_arg.y = arg.trim_prefix("--pelvis-y-scale=").to_float()
		elif arg.begins_with("--foot-lock-max="):
			foot_lock_max_arg = arg.trim_prefix("--foot-lock-max=").to_float()
		elif arg.begins_with("--foot-lock="):
			foot_lock_arg = arg.trim_prefix("--foot-lock=").to_float()
	_build_course()
	character = CharacterScene.instantiate()
	character.body_id = body_arg
	character.loco_scale_override = loco_scale_arg
	character.leg_offset_override = leg_offset_arg
	character.pelvis_scale_override = pelvis_scale_arg
	character.foot_lock_override = foot_lock_arg
	character.foot_lock_max_override = foot_lock_max_arg
	add_child(character)
	match foot_ik_arg:
		"off":
			character.foot_ik_mode = CharacterScript.FootIKMode.OFF
		"position":
			character.foot_ik_mode = CharacterScript.FootIKMode.POSITION
		"full":
			character.foot_ik_mode = CharacterScript.FootIKMode.FULL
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
	# 二次モーションの既定。通常起動と二次モーションのシナリオでは
	# 有効、入力再生と代表カット・ギャラリーでは無効にする。
	var secondary_on := mode == "play" or secondary_seq or secondary_face
	if secondary_arg == "on":
		secondary_on = true
	elif secondary_arg == "off":
		secondary_on = false
	character.secondary.gaze_enabled = secondary_on
	character.secondary.hand_enabled = secondary_on
	character.secondary.face_enabled = secondary_on
	character.secondary.hair_enabled = secondary_on
	# 反応レイヤーの既定。通常起動と衝撃シナリオでは有効、入力再生と
	# 代表カット・ギャラリーでは無効にする。
	var reaction_on := mode == "play" or reaction_seq
	if reaction_arg == "on":
		reaction_on = true
	elif reaction_arg == "off":
		reaction_on = false
	character.reaction.enabled = reaction_on
	character.reaction.mode = 0 if reaction_mode_arg == "anim" else 1
	if secondary_seq:
		gaze_marker = MeshInstance3D.new()
		var marker_mesh := SphereMesh.new()
		marker_mesh.radius = 0.08
		marker_mesh.height = 0.16
		marker_mesh.material = _material(Color(0.9, 0.25, 0.2))
		gaze_marker.mesh = marker_mesh
		add_child(gaze_marker)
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
	if reaction_seq:
		_build_reaction_conditions()
	elif mode != "play":
		_build_timeline()
	hud.visible = mode != "preview"
	if gallery_seq or reaction_seq:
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
	# 階段（見た目は段、当たり判定は斜面）
	for i in 6:
		_add_box(Vector3(16, 0.09 + i * 0.18, -5.0 - i * 0.32),
				Vector3(3, 0.18, 0.32), Color(0.55, 0.5, 0.5), 0.0, false)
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
	hud.text = "WASD 移動 / Shift 走行 / Space ジャンプ / F 向き固定 / C しゃがみ / E 操作 / Tab 日常・拡張動作 / I 足IK / T 転換方式 / G 視線 / H 手IK / J 表情 / X 衝撃 / 1/2/3/4 体 / R 初期位置"
	hud.text += "\n体: " + character.body_label()
	hud.text += "\n足IK: " + ["off", "position", "full"][character.foot_ik_mode]
	hud.text += " / 転換: " + ["off", "phase", "decouple", "lock", "step",
			"combined"][character.turn_mode]
	if character.heading_fixed:
		hud.text += "\n向き固定モード"
	var posture_names := ["通常", "しゃがみ", "運搬", "押す", "着座"]
	hud.text += "\n姿勢: " + posture_names[character.posture]
	var sec = character.secondary
	hud.text += "\n二次: 視線%s 手IK%s 表情%s 揺れ物%s" % [
		"ON" if sec.gaze_enabled else "off",
		"ON" if sec.hand_enabled else "off",
		"ON" if sec.face_enabled else "off",
		"該当なし（髪骨なし）" if not sec.hair_available else "ON"]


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
			KEY_T:
				character.turn_mode = (character.turn_mode + 1) % 6
				_update_hud()
			KEY_1, KEY_2, KEY_3, KEY_4:
				var bodies := ["mesh2motion", "rocketbox",
						"rocketbox-facial", "mpfb"]
				var index := [KEY_1, KEY_2, KEY_3, KEY_4].find(event.keycode)
				character.set_body(bodies[index])
				_update_hud()
			KEY_G:
				character.secondary.gaze_enabled = \
						not character.secondary.gaze_enabled
				_update_hud()
			KEY_H:
				character.secondary.hand_enabled = \
						not character.secondary.hand_enabled
				_update_hud()
			KEY_J:
				character.secondary.face_enabled = \
						not character.secondary.face_enabled
				_update_hud()
			KEY_X:
				# 正面からの強い衝撃。Shift併用で横からの衝撃。
				var facing: Vector3 = character.facing_dir()
				var right := Vector3(facing.z, 0.0, -facing.x)
				if Input.is_key_pressed(KEY_SHIFT):
					character.reaction.apply_impulse(-right, 4.0, "left", "chest")
				else:
					character.reaction.apply_impulse(-facing, 4.0, "front", "chest")
			KEY_R:
				character.global_position = Vector3.ZERO
				character.velocity = Vector3.ZERO
				push_crate.position = Vector3(-8, 0.5, -8.0)


# 近くの小道具に対する操作。椅子はアンカー近傍、箱は台の前、
# 木箱は押す位置にいるときだけ受け付ける。自動接近はしない。
# 押す開始位置。体専用調整で前方へ寄せる場合がある。手IK目標の
# 定義（木箱の面に対する位置）は変えない。
func _push_anchor() -> Vector3:
	return PUSH_ANCHOR + Vector3(0, 0, -character.push_forward_offset)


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
			elif pos.distance_to(_push_anchor()) < 0.8:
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
		character.target_speed = character.back_speed() if input.y > 0 \
				else character.walk_speed()
		if input.x != 0 and input.y == 0:
			character.target_speed = character.strafe_speed()
	else:
		character.target_speed = character.run_speed() if running \
				else character.walk_speed()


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
	var walk: float = character.walk_speed()
	var run: float = character.run_speed()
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
	if mode == "preview" and gallery_seq:
		_build_daily_timeline()
		return
	if mode == "preview" and secondary_face:
		_build_face_timeline()
		return
	if mode == "preview" and secondary_seq:
		_build_secondary_timeline()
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
			character.back_speed(), true))
	_phase(2.0, "横移動左（向き固定）", func() -> void: _move(Vector3(-1, 0, 0),
			character.strafe_speed(), true))
	_phase(2.0, "横移動右（向き固定）", func() -> void: _move(Vector3(1, 0, 0),
			character.strafe_speed(), true))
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
		_move(Vector3(0, 0, -1), character.crouch_speed()))
	_phase(1.0, "しゃがみ解除", func() -> void:
		character.set_crouch(false)
		_move(Vector3.ZERO, 0))
	_phase(0.5, "台へ移動", func() -> void:
		_teleport(CARRY_ANCHOR)
		character.set_facing(Vector3(0, 0, -1))
		_move(Vector3.ZERO, 0))
	_phase(1.5, "拾う", func() -> void: character.start_carry())
	_phase(4.0, "運搬歩行", func() -> void:
		_move(Vector3(0, 0, 1), character.carry_speed()))
	_phase(1.0, "運搬停止", func() -> void: _move(Vector3.ZERO, 0))
	_phase(1.5, "置く", func() -> void: character.drop_carry())
	_phase(0.5, "椅子へ移動", func() -> void:
		_teleport(Vector3(4, 0, -4.2))
		character.set_facing(Vector3(0, 0, -1))
		_move(Vector3.ZERO, 0))
	_phase(1.55, "椅子へ歩行", func() -> void:
		_move(Vector3(0, 0, -1), character.walk_speed()))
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
		_teleport(_push_anchor())
		character.set_facing(Vector3(0, 0, -1))
		_move(Vector3.ZERO, 0))
	_phase(0.5, "押す構え", func() -> void: character.start_push())
	_phase(5.0, "押す", func() -> void:
		_move(Vector3(0, 0, -1), character.push_speed()))
	_phase(1.0, "押す解除", func() -> void:
		character.stop_push()
		_move(Vector3.ZERO, 0))
	_phase(3.0, "話す待機", func() -> void:
		character.play_single("idle_talking"))


# 二次モーションのシナリオ。視線対象は_physics_processで決める。
func _build_secondary_timeline() -> void:
	var walk: float = character.walk_speed()
	var run: float = character.run_speed()
	_phase(3.0, "待機視線", func() -> void: _move(Vector3.ZERO, 0))
	_phase(4.0, "歩行視線", func() -> void: _move(Vector3(0, 0, -1), walk))
	_phase(3.0, "走行視線", func() -> void: _move(Vector3(0, 0, -1), run))
	_phase(1.5, "停止", func() -> void: _move(Vector3.ZERO, 0))
	_phase(2.5, "転換視線", func() -> void: _move(Vector3(1, 0, 0), walk))
	_phase(0.5, "台へ移動", func() -> void:
		_teleport(CARRY_ANCHOR)
		character.set_facing(Vector3(0, 0, -1))
		_move(Vector3.ZERO, 0))
	_phase(1.5, "拾う", func() -> void: character.start_carry())
	_phase(4.0, "運搬歩行", func() -> void:
		_move(Vector3(0, 0, 1), character.carry_speed()))
	_phase(1.0, "運搬停止", func() -> void: _move(Vector3.ZERO, 0))
	_phase(1.5, "置く", func() -> void: character.drop_carry())
	_phase(0.5, "木箱へ移動", func() -> void:
		_teleport(_push_anchor())
		character.set_facing(Vector3(0, 0, -1))
		_move(Vector3.ZERO, 0))
	_phase(0.5, "押す構え", func() -> void: character.start_push())
	_phase(5.0, "押す", func() -> void:
		_move(Vector3(0, 0, -1), character.push_speed()))
	_phase(1.0, "押す解除", func() -> void:
		character.stop_push()
		_move(Vector3.ZERO, 0))


# 表情の近距離シナリオ。facial版で撮る前提で、通常版では
# シェイプキーが無いため表情は変わらない（比較用）。
func _build_face_timeline() -> void:
	_phase(0.5, "顔へ移動", func() -> void:
		_teleport(Vector3(0, 0, 0))
		character.set_facing(Vector3(0, 0, 1))
		_move(Vector3.ZERO, 0)
		character.secondary.expression_preset = "neutral")
	_phase(2.0, "中立とまばたき", func() -> void:
		character.secondary.expression_preset = "neutral")
	_phase(2.0, "喜び", func() -> void:
		character.secondary.expression_preset = "smile")
	_phase(2.0, "驚き", func() -> void:
		character.secondary.expression_preset = "surprise")
	_phase(2.0, "怒り", func() -> void:
		character.secondary.expression_preset = "angry")
	_phase(2.0, "悲しみ", func() -> void:
		character.secondary.expression_preset = "sad")
	_phase(3.0, "話す口", func() -> void:
		character.secondary.expression_preset = "smile")
	_phase(1.5, "中立", func() -> void:
		character.secondary.expression_preset = "neutral"
		character.secondary.mouth_level = 0.0)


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
		_diag = {"fwd": [], "lat": [], "vert": [], "foot0": [], "foot1": [],
				"band10": [], "band20": [], "band30": [],
				"thr10": [], "thr20": [], "thr50": [], "ball": [],
				"anim": [], "pelvis_y": [], "pelvis_x": [], "pelvis_z": [],
				"knee0": [], "knee1": [], "contact_frames": [0, 0]}
		_prev_balls.clear()
		_prev_anim_feet.clear()
		_ankle_lift_max = 0.0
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
	if phase_name in ["待機", "歩行", "走行"] \
			and timeline_time > (0.5 if phase_name == "待機" else 1.0):
		var pitch_key: String = {"待機": "idle", "歩行": "walk",
				"走行": "run"}[phase_name]
		if not _head_pitch_samples.has(pitch_key):
			_head_pitch_samples[pitch_key] = []
		_head_pitch_samples[pitch_key].append(rad_to_deg(asin(clampf(
				character.secondary.head_forward.y, -1.0, 1.0))))
	if phase_name == "待機" and timeline_time > 0.5 and feet.size() == 2:
		_h0_samples.append(feet[0].y)
		_h0_samples.append(feet[1].y)
	if phase_name in ["歩行", "走行"]:
		var target: float = character.walk_speed() if phase_name == "歩行" \
			else character.run_speed()
		if timeline_time <= delta and speed >= target * 0.5:
			_delay50 = -2.0 # 開始時点で到達済み。応答として測らない
		if _delay50 == -1.0 and speed >= target * 0.5:
			_delay50 = timeline_time
		if _delay90 < 0.0 and speed >= target * 0.9:
			_delay90 = timeline_time
		if _steady_start_time < 0.0 and timeline_time >= 1.0:
			_steady_start_time = timeline_time
			_steady_start_pos = character.global_position
		if timeline_time > 1.0 and _h0 >= 0.0 and feet.size() == 2:
			_ankle_lift_max = maxf(_ankle_lift_max,
					maxf(feet[0].y, feet[1].y) - _h0)
		if timeline_time > 1.0 and _h0 >= 0.0 and character.is_on_floor() \
				and absf(speed - target) <= target * 0.05 \
				and feet.size() == 2 and _prev_feet.size() == 2 and delta > 0.0:
			_measure_slip_diag(feet, delta)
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


# 足滑りの補助計測。移動方向は-Z固定の区間だけが対象（歩行・走行）。
func _measure_slip_diag(feet: Array[Vector3], delta: float) -> void:
	var balls: Array[Vector3] = character.ball_world_positions()
	var anim_feet: Array[Vector3] = character.anim_foot_world_positions()
	for i in 2:
		var v: Vector3 = (feet[i] - _prev_feet[i]) / delta
		var mag := Vector2(v.x, v.z).length()
		var lift: float = feet[i].y - _h0
		if lift <= 0.01:
			_diag["thr10"].append(mag)
		if lift <= 0.02:
			_diag["thr20"].append(mag)
		if lift <= 0.05:
			_diag["thr50"].append(mag)
		if lift <= 0.03:
			_diag["contact_frames"][i] += 1
			_diag["fwd"].append(-v.z)
			_diag["lat"].append(absf(v.x))
			_diag["vert"].append(absf(v.y))
			_diag["foot%d" % i].append(mag)
			if lift <= 0.01:
				_diag["band10"].append(mag)
			elif lift <= 0.02:
				_diag["band20"].append(mag)
			else:
				_diag["band30"].append(mag)
			if _prev_balls.size() == 2:
				var bv: Vector3 = (balls[i] - _prev_balls[i]) / delta
				_diag["ball"].append(Vector2(bv.x, bv.z).length())
			if _prev_anim_feet.size() == 2:
				var av: Vector3 = (anim_feet[i] - _prev_anim_feet[i]) / delta
				_diag["anim"].append(Vector2(av.x, av.z).length())
		var joints: Array[Vector3] = character.leg_joint_positions(i)
		var thigh_dir: Vector3 = (joints[1] - joints[0]).normalized()
		var calf_dir: Vector3 = (joints[2] - joints[1]).normalized()
		_diag["knee%d" % i].append(rad_to_deg(thigh_dir.angle_to(calf_dir)))
	var pelvis: Vector3 = character.pelvis_world_position()
	_diag["pelvis_y"].append(pelvis.y)
	# 骨盤位置はキャラクター原点からの相対で集める（モディファイア適用前の値）。
	_diag["pelvis_x"].append(pelvis.x - character.global_position.x)
	_diag["pelvis_z"].append(pelvis.z - character.global_position.z)
	_prev_balls = balls
	_prev_anim_feet = anim_feet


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
# 足IKの前後比較専用。階段の地面は斜面状の当たり判定を指す。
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
		var error: float = feet[i].y - (hit["position"].y
				+ character.ankle_height)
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


func _diag_stats(values: Array) -> Dictionary:
	var floats: Array[float] = []
	for value in values:
		floats.append(value)
	if floats.is_empty():
		return {"samples": 0}
	return {"median": snappedf(_median(floats), 0.001),
			"p90": snappedf(_percentile(floats, 0.9), 0.001),
			"samples": floats.size()}


func _slip_diag_summary() -> Dictionary:
	var out := {}
	for key in ["fwd", "lat", "vert", "foot0", "foot1", "band10", "band20",
			"band30", "thr10", "thr20", "thr50", "ball", "anim",
			"knee0", "knee1"]:
		out[key] = _diag_stats(_diag.get(key, []))
	var pelvis_y: Array = _diag.get("pelvis_y", [])
	if not pelvis_y.is_empty():
		out["pelvis_y_range_m"] = snappedf(pelvis_y.max() - pelvis_y.min(), 0.001)
		out["pelvis_y_median_m"] = snappedf(_median(_to_floats(pelvis_y)), 0.001)
	for axis in ["x", "z"]:
		var values: Array = _diag.get("pelvis_" + axis, [])
		if not values.is_empty():
			out["pelvis_%s_range_m" % axis] = snappedf(values.max() - values.min(), 0.001)
	out["contact_frames"] = _diag.get("contact_frames", [0, 0])
	return out


func _to_floats(values: Array) -> Array[float]:
	var out: Array[float] = []
	for value in values:
		out.append(value)
	return out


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
	if phase_name in ["待機", "歩行", "走行"]:
		var pitch_key: String = {"待機": "idle", "歩行": "walk",
				"走行": "run"}[phase_name]
		var pitches: Array = _head_pitch_samples.get(pitch_key, [])
		if not _eval.has("head_pitch_deg"):
			_eval["head_pitch_deg"] = {}
		var pitch_values: Array[float] = []
		for value in pitches:
			pitch_values.append(value)
		_eval["head_pitch_deg"][pitch_key] = {
			"median_deg": snappedf(_median(pitch_values), 0.1),
			"samples": pitch_values.size(),
		}
	if phase_name == "待機" and _h0 < 0.0 and not _h0_samples.is_empty():
		_h0 = _median(_h0_samples)
		_eval["h0_m"] = snappedf(_h0, 0.001)
	elif phase_name in ["歩行", "走行"]:
		var key := "walk" if phase_name == "歩行" else "run"
		var target: float = character.walk_speed() if key == "walk" \
			else character.run_speed()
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
			"ankle_lift_max_m": snappedf(_ankle_lift_max, 0.001),
		}
		entry["slip_diag"] = _slip_diag_summary()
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
		print(JSON.stringify({"implementation": "godot-body-swap",
				"body": character.body_id, "phases": metrics}, "  "))
		_eval["implementation"] = "godot-body-swap"
		_eval["body"] = character.body_id
		if not _eval.has("foot_ik"):
			_eval["foot_ik"] = {}
		_eval["foot_ik"]["mode"] = ["off", "position", "full"][character.foot_ik_mode]
		_eval["loco_scale"] = snappedf(character.loco_scale, 0.001)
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
		_eval["secondary"] = _secondary_summary()
		print("EVAL_SUMMARY ", JSON.stringify(_eval))
	elif secondary_seq or secondary_face:
		print("EVAL_SUMMARY ", JSON.stringify({
			"implementation": "godot-body-swap",
			"body": character.body_id,
			"secondary": _secondary_summary()}))
	get_tree().quit()


func _secondary_summary() -> Dictionary:
	var sec = character.secondary
	var by_phase := {}
	for phase in _sec_hand_err_by_phase:
		var values: Array[float] = []
		for value in _sec_hand_err_by_phase[phase]:
			values.append(value)
		by_phase[phase] = {
			"median_m": snappedf(_median(values), 0.001),
			"p90_m": snappedf(_percentile(values, 0.9), 0.001),
			"samples": values.size(),
		}
	return {
		"gaze_enabled": sec.gaze_enabled,
		"hand_enabled": sec.hand_enabled,
		"face_enabled": sec.face_enabled,
		"face_available": sec.face_available,
		"hair_available": sec.hair_available,
		"arm_lengths_m": sec.arm_lengths,
		"hand_error_median_m": snappedf(_median(_sec_hand_err), 0.001),
		"hand_error_max_m": snappedf(
				_sec_hand_err.max() if not _sec_hand_err.is_empty()
				else -1.0, 0.001),
		"hand_error_pre_median_m": snappedf(
				_median(_sec_hand_pre_err), 0.001),
		"hand_samples": _sec_hand_err.size(),
		"hand_error_p90_m": snappedf(
				_percentile(_sec_hand_err, 0.9), 0.001),
		"hand_error_by_phase": by_phase,
		"push_reach_ratio_median": snappedf(
				_median(_push_reach_ratios), 0.001),
		"push_reach_samples": _push_reach_ratios.size(),
		"gaze_error_median_deg": snappedf(_median(_sec_gaze_err), 0.1),
		"gaze_error_p90_deg": snappedf(
				_percentile(_sec_gaze_err, 0.9), 0.1),
		"gaze_samples": _sec_gaze_err.size(),
	}


func _update_secondary(delta: float) -> void:
	character.carry_box_world_pos = carry_ground_box.global_position
	character.push_crate_world_pos = push_crate.global_position
	var sec = character.secondary
	var pos := character.global_position
	if mode == "play":
		# カメラの向いている方向へ視線を向ける。
		var forward := -camera.global_transform.basis.z
		forward.y = 0.0
		sec.gaze_target_pos = pos + forward.normalized() * 6.0 \
				+ Vector3(0, 1.5, 0)
		sec.gaze_has_target = true
		return
	if secondary_face:
		sec.gaze_has_target = false
		# まばたきと口は決定的なタイムラインで駆動する。
		sec.blink_override = -1.0
		if phase_name == "中立とまばたき":
			var t := timeline_time
			sec.blink_override = sin(clampf((t - 0.6) / 0.3, 0.0, 1.0) * PI) \
					if t >= 0.6 and t <= 0.9 else 0.0
		if phase_name == "話す口":
			sec.mouth_level = 0.5 + 0.5 * sin(timeline_time * 9.0)
		else:
			sec.mouth_level = 0.0
		return
	if secondary_seq:
		sec.gaze_has_target = true
		match phase_name:
			"待機視線":
				sec.gaze_target_pos = pos + Vector3(
						3.0 * sin(_elapsed * 0.8), 1.5, -3.0)
			"歩行視線":
				sec.gaze_target_pos = pos + Vector3(
						3.0 * sin(timeline_time * 1.2), 1.5, -4.0)
			"走行視線", "停止":
				sec.gaze_target_pos = pos + character.facing_dir() * 8.0 \
						+ Vector3(0, 1.4, 0)
			"転換視線":
				sec.gaze_target_pos = pos + Vector3(6.0, 1.5, 0.0)
			"拾う", "運搬歩行", "運搬停止", "置く":
				sec.gaze_target_pos = carry_ground_box.global_position \
						if character.posture != CharacterScript.Posture.CARRY \
						else pos + character.facing_dir() * 4.0 \
								+ Vector3(0, 1.3, 0)
			"押す構え", "押す", "押す解除":
				sec.gaze_target_pos = push_crate.global_position \
						+ Vector3(0, 0.3, 0)
			_:
				sec.gaze_target_pos = pos + character.facing_dir() * 5.0 \
						+ Vector3(0, 1.5, 0)
		if gaze_marker:
			gaze_marker.global_position = sec.gaze_target_pos
	elif mode == "replay" and sec.gaze_enabled:
		# 入力再生で二次モーションを有効にした場合の視線計測用。
		var facing: Vector3 = character.facing_dir()
		var right := Vector3(facing.z, 0.0, -facing.x)
		sec.gaze_target_pos = pos + facing * 5.0 \
				+ right * 2.0 * sin(_elapsed * 0.5) + Vector3(0, 1.5, 0)
		sec.gaze_has_target = true
	else:
		sec.gaze_has_target = false
	# 補助計測。握り区間の手と目標の距離、視線の角度誤差を集める。
	if sec.hand_weight_desired > 0.5 and timeline_time > 0.3:
		if not _sec_hand_err_by_phase.has(phase_name):
			_sec_hand_err_by_phase[phase_name] = []
		for i in 2:
			var hand_err: float = sec.hand_final[i].distance_to(
					sec.grip_targets[i])
			_sec_hand_err.append(hand_err)
			_sec_hand_err_by_phase[phase_name].append(hand_err)
			_sec_hand_pre_err.append(
					sec.hand_pre[i].distance_to(sec.grip_targets[i]))
			if phase_name == "押す" and sec.arm_lengths[i] > 0.0:
				_push_reach_ratios.append(sec.shoulder_world[i].distance_to(
						sec.grip_targets[i]) / sec.arm_lengths[i])
	if sec.gaze_has_target and _elapsed > 1.0:
		var error: float = sec.gaze_error_deg()
		if error >= 0.0:
			_sec_gaze_err.append(error)


func _physics_process(delta: float) -> void:
	physics_ticks += 1
	if reaction_seq:
		_run_reaction(delta)
	elif mode == "play":
		_play_input()
	else:
		_run_timeline(delta)
	_update_secondary(delta)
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
	if mode == "preview" and secondary_face:
		# 表情の近距離カット。顔が画面の大半を占める距離で撮る。
		target = character.global_position + Vector3(0, 1.52, 0)
		camera.global_position = target + Vector3(0.18, 0.05, 0.65)
	elif reaction_seq:
		target = character.global_position + Vector3(0, 0.9, 0)
		camera.global_position = target + Vector3(3.4, 1.2, 2.6)
	elif mode == "preview" and secondary_seq:
		# 二次モーションの確認用に寄った斜め前カメラ。
		target = character.global_position + Vector3(0, 1.1, 0)
		camera.global_position = target + Vector3(3.0, 1.0, 0.8)
	elif mode == "preview":
		# docs/evaluation.mdの共通カメラの方向・FOV・注視点を保ち、
		# 距離だけ0.7倍に寄せる。体同士の比較が目的の実装では、
		# 腕などの破綻が見える大きさ（画面高さの4〜6割）で撮る。
		# 絶対距離は規約から外れる局所的な逸脱で、READMEに記録する。
		match preview_camera:
			"front":
				offset = Vector3(0, 0.35, -3.85)
			"diag":
				offset = Vector3(2.73, 0.91, 2.73)
			_:
				offset = Vector3(3.85, 0.35, 0)
		camera.global_position = target + offset
	else:
		offset = Vector3(sin(cam_yaw) * cos(cam_pitch), sin(cam_pitch),
				cos(cam_yaw) * cos(cam_pitch)) * cam_distance
		camera.global_position = target + offset
	camera.look_at(target)
	if capture_dir != "" and physics_ticks > capture_count * capture_stride and not capturing:
		capturing = true
		capture_camera.global_transform = camera.global_transform
		RenderingServer.force_draw(false)
		var image := capture_viewport.get_texture().get_image()
		image.save_png("%s/frame%08d.png" % [capture_dir, capture_count])
		capture_count += 1
		capturing = false


# --- 反応レイヤーの衝撃シナリオ ---
# 中核24条件（方向4×強さ3×移動2、部位は胸）と部位補助8条件
# （方向2×強さ2×部位2、歩行中）。強さは速度変化換算の衝撃で、
# 弱1.2・中2.4・強4.0 m/s。合格条件はREADMEに事前固定する。

func _build_reaction_conditions() -> void:
	var strengths := {"weak": 1.2, "medium": 2.4, "strong": 4.0}
	for dir_name in ["front", "back", "left", "right"]:
		for strength in strengths:
			for moving in [false, true]:
				_reaction_conditions.append({
					"dir": dir_name, "strength": strength,
					"dv": strengths[strength], "part": "chest",
					"moving": moving})
	for dir_name in ["front", "left"]:
		for strength in ["medium", "strong"]:
			for part in ["pelvis", "shoulder"]:
				_reaction_conditions.append({
					"dir": dir_name, "strength": strength,
					"dv": strengths[strength], "part": part,
					"moving": true})
	if reaction_limit > 0:
		_reaction_conditions = _reaction_conditions.slice(0, reaction_limit)
	# 録画（capture指定）では代表条件だけに絞る。
	if capture_dir != "":
		var picked: Array = []
		for cond in _reaction_conditions:
			var key := "%s/%s/%s/%s" % [cond["dir"], cond["strength"],
					cond["part"], "walk" if cond["moving"] else "idle"]
			if key in ["front/weak/chest/idle", "left/medium/chest/walk",
					"front/strong/chest/idle", "back/strong/chest/walk",
					"right/medium/chest/walk", "left/strong/pelvis/walk",
					"front/strong/shoulder/walk", "back/medium/chest/idle"]:
				picked.append(cond)
		_reaction_conditions = picked


func _run_reaction(delta: float) -> void:
	_elapsed += delta
	_reaction_t += delta
	_reaction_frames += 1
	match _reaction_phase:
		"":
			_next_reaction_condition()
		"pre":
			if _reaction_t >= 1.0:
				var cond: Dictionary = _reaction_conditions[_reaction_index]
				var facing: Vector3 = character.facing_dir()
				var right := Vector3(facing.z, 0.0, -facing.x)
				var push := Vector3.ZERO
				match cond["dir"]:
					"front":
						push = -facing
					"back":
						push = facing
					"left":
						push = -right
					"right":
						push = right
				_reaction_start_pos = character.global_position
				_reaction_wall_start = Time.get_ticks_usec()
				_reaction_frames = 0
				character.reaction.apply_impulse(push, cond["dv"],
						cond["dir"], cond["part"])
				_reaction_phase = "wait"
				_reaction_t = 0.0
		"wait":
			if not character.reaction.is_active() or _reaction_t >= 9.0:
				_record_reaction_condition()
				_next_reaction_condition()


func _next_reaction_condition() -> void:
	_reaction_index += 1
	if _reaction_index >= _reaction_conditions.size():
		_finish_reaction()
		return
	var cond: Dictionary = _reaction_conditions[_reaction_index]
	_teleport(Vector3(0, 0, 2))
	character.set_facing(Vector3(0, 0, -1))
	character.velocity = Vector3.ZERO
	if cond["moving"]:
		_move(Vector3(0, 0, -1), character.walk_speed())
	else:
		_move(Vector3.ZERO, 0)
	phase_name = "%s %s %s %s" % [cond["dir"], cond["strength"],
			cond["part"], "walk" if cond["moving"] else "idle"]
	_update_hud()
	_reaction_phase = "pre"
	_reaction_t = 0.0


func _record_reaction_condition() -> void:
	var cond: Dictionary = _reaction_conditions[_reaction_index]
	var result: Dictionary = character.reaction.last_result.duplicate()
	result["dir"] = cond["dir"]
	result["strength"] = cond["strength"]
	result["dv"] = cond["dv"]
	result["part"] = cond["part"]
	result["moving"] = cond["moving"]
	result["root_displacement_m"] = snappedf(Vector2(
			character.global_position.x - _reaction_start_pos.x,
			character.global_position.z - _reaction_start_pos.z).length(), 0.001)
	# 物理処理時間は壁時計をフレーム数で割った平均。固定フレーム
	# レートのヘッドレス実行では処理時間そのものになる。
	result["physics_ms_per_frame"] = snappedf(
			(Time.get_ticks_usec() - _reaction_wall_start) / 1000.0
			/ maxf(_reaction_frames, 1), 0.001)
	result["timed_out"] = character.reaction.is_active()
	_reaction_results.append(result)


func _finish_reaction() -> void:
	_reaction_phase = "done"
	var fallen := 0
	var weak_fallen := 0
	var strong_fallen := 0
	var strong_total := 0
	var timeouts := 0
	var recoveries: Array[float] = []
	var jumps: Array[float] = []
	for result in _reaction_results:
		if result.get("fallen", false):
			fallen += 1
			recoveries.append(result.get("recovery_time_s", 0.0))
			jumps.append(result.get("pelvis_jump_max_m", 0.0))
		if result["strength"] == "weak" and result.get("fallen", false):
			weak_fallen += 1
		if result["strength"] == "strong":
			strong_total += 1
			if result.get("fallen", false):
				strong_fallen += 1
		if result.get("settle_timeout", false) or result.get("timed_out", false):
			timeouts += 1
	print("REACTION_SUMMARY ", JSON.stringify({
		"implementation": "godot-body-swap",
		"body": character.body_id,
		"mode": reaction_mode_arg,
		"conditions": _reaction_results.size(),
		"fallen": fallen,
		"weak_fallen": weak_fallen,
		"strong_fallen": strong_fallen,
		"strong_total": strong_total,
		"timeouts": timeouts,
		"recovery_median_s": snappedf(_median(recoveries), 0.001),
		"pelvis_jump_max_m": snappedf(
				jumps.max() if not jumps.is_empty() else -1.0, 0.001),
		"results": _reaction_results,
	}))
	get_tree().quit()
