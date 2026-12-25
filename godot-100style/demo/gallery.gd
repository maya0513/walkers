extends Node3D
## 動作ギャラリー録画（--gallery）。所持クリップ15件を原点固定で
## 単体再生し、最後に制御による後退・横移動を見せる。代表カットと
## 計測には使わない。撮影はSubViewportの強制描画で行い、
## --capture=<dir> へPNGフレーム列を書き出す。

const ModelScene := preload("res://character/assets/gray_humanoid.glb")
const CharacterScene := preload("res://character/character.tscn")
const FPS := 60.0
const WALK_SPEED := 0.912

var _viewport: SubViewport
var _camera: Camera3D
var _label: Label
var _model: Node3D
var _player: AnimationPlayer
var _skeleton: Skeleton3D
var _character_skeleton: Skeleton3D
var _character: CharacterBody3D
var _character_tree: AnimationTree
var _capture_dir := ""
var _capture_stride := 2
var _capture_index := 0
var _started := false


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--capture="):
			_capture_dir = arg.trim_prefix("--capture=")
		elif arg.begins_with("--capture-stride="):
			_capture_stride = maxi(1, int(arg.trim_prefix("--capture-stride=")))
	_build_scene()


func _process(_delta: float) -> void:
	if not _started:
		_started = true
		_run()


func _timeline() -> Array[Dictionary]:
	# framesは60fps換算。ループするクリップは整数周期分を再生する。
	return [
		{"label": "godot-100style 動作ギャラリー（斜め・通常速度）\nクリップ単体再生。発進・停止・旋回クリップは制御では未使用\n該当クリップなし: ジャンプ / しゃがみ / 着席 / 第2層 / 第3層", "clip": "Idle", "frames": 72},
		{"label": "01/15 待機 (Idle)", "clip": "Idle", "frames": 90},
		{"label": "02/15 歩行 (Walk)", "clip": "Walk", "frames": 160},
		{"label": "03/15 走行・ジョグ (Jog)", "clip": "Jog", "frames": 138},
		{"label": "04/15 発進・歩行、左足 (StartWalkL)", "clip": "StartWalkL", "frames": 82},
		{"label": "05/15 発進・歩行、右足 (StartWalkR)", "clip": "StartWalkR", "frames": 82},
		{"label": "06/15 停止・歩行、左足 (StopWalkL)", "clip": "StopWalkL", "frames": 66},
		{"label": "07/15 停止・歩行、右足 (StopWalkR)", "clip": "StopWalkR", "frames": 66},
		{"label": "08/15 発進・ジョグ、左足 (StartJogL)", "clip": "StartJogL", "frames": 72},
		{"label": "09/15 発進・ジョグ、右足 (StartJogR)", "clip": "StartJogR", "frames": 72},
		{"label": "10/15 停止・ジョグ、左足 (StopJogL)", "clip": "StopJogL", "frames": 72},
		{"label": "11/15 停止・ジョグ、右足 (StopJogR)", "clip": "StopJogR", "frames": 72},
		{"label": "12/15 旋回90度、左 (Turn90L)", "clip": "Turn90L", "frames": 96},
		{"label": "13/15 旋回90度、右 (Turn90R)", "clip": "Turn90R", "frames": 96},
		{"label": "14/15 旋回180度、左 (Turn180L)", "clip": "Turn180L", "frames": 84},
		{"label": "15/15 旋回180度、右 (Turn180R)", "clip": "Turn180R", "frames": 84},
		{"label": "制御: 後退（向きを進行方向へ寄せる方式）", "control_dir": Vector3(0, 0, 1), "frames": 180},
		{"label": "制御: 横移動（向きを進行方向へ寄せる方式）", "control_dir": Vector3(1, 0, 0), "frames": 180},
	]


func _run() -> void:
	if _capture_dir != "":
		DirAccess.make_dir_recursive_absolute(_capture_dir)
	var total := 0
	for entry in _timeline():
		_label.text = entry["label"]
		var frames: int = entry["frames"]
		if entry.has("clip"):
			_show_model()
			var clip: String = entry["clip"]
			var length := _player.get_animation(clip).length
			_player.play(clip)
			for i in frames:
				_player.seek(fmod(i / FPS, length), true)
				_update_camera(Vector3.ZERO)
				await _step_and_capture(i)
		else:
			_show_character()
			_character.input_direction = entry["control_dir"]
			_character.target_speed = WALK_SPEED
			for i in frames:
				# 画面ロック中の提示間引きに引きずられないよう、物理と
				# アニメーションは固定60fpsで手動で進める。
				_character._physics_process(1.0 / FPS)
				_character_tree.advance(1.0 / FPS)
				_update_camera(_character.global_position)
				await _step_and_capture(i)
			_character.input_direction = Vector3.ZERO
			_character.target_speed = 0.0
		total += frames
	print("GALLERY_DONE frames=", total, " captured=", _capture_index)
	get_tree().quit()


func _step_and_capture(frame_in_entry: int) -> void:
	if _capture_dir != "" and frame_in_entry % _capture_stride == 0:
		_skeleton.force_update_all_bone_transforms()
		_character_skeleton.force_update_all_bone_transforms()
		_label.reset_size()
		_label.queue_redraw()
		RenderingServer.force_draw(false)
		await RenderingServer.frame_post_draw
		var image := _viewport.get_texture().get_image()
		image.save_png(_capture_dir.path_join("frame%08d.png" % _capture_index))
		_capture_index += 1


func _show_model() -> void:
	_model.visible = true
	_character.visible = false
	_character.set_physics_process(false)


func _show_character() -> void:
	if _character_tree == null:
		for child in _character.get_children():
			if child is AnimationTree:
				_character_tree = child
		_character_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_model.visible = false
	_character.visible = true
	_character.set_physics_process(false)
	_character.global_position = Vector3(0, 0.1, 0)
	_character.velocity = Vector3.ZERO
	# 初期の向きは-Z。後退・横移動は入力方向へ向き直して進む。
	_character.rotation.y = PI


func _update_camera(focus: Vector3) -> void:
	# docs/evaluation.mdの斜めカメラ方向・FOV・注視点を保ち、
	# 視認性のためオフセットだけ規約値の0.7倍にする（局所逸脱）。
	# 対象点は体から高さ1.1m。代表カットと同一設定。
	var target := focus + Vector3(0, 1.1, 0)
	_camera.global_position = target + Vector3(2.73, 0.91, 2.73)
	_camera.look_at(target)


func _build_scene() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(960, 540)
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var container := SubViewportContainer.new()
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.stretch = true
	add_child(container)
	container.add_child(_viewport)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	_viewport.add_child(sun)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.10, 0.16, 0.25)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.7, 0.72, 0.75)
	e.ambient_light_energy = 0.8
	env.environment = e
	_viewport.add_child(env)

	var ground := StaticBody3D.new()
	ground.position = Vector3(0, -0.5, 0)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(40, 1, 40)
	shape.shape = box
	ground.add_child(shape)
	var mesh := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(40, 1, 40)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://demo/checker.gdshader")
	# 灰色マネキンとのコントラスト確保のため録画時だけ暗色にする。
	mat.set_shader_parameter("light_cell", Color(0.13, 0.15, 0.17))
	mat.set_shader_parameter("dark_cell", Color(0.07, 0.08, 0.10))
	bm.material = mat
	mesh.mesh = bm
	ground.add_child(mesh)
	_viewport.add_child(ground)

	_model = ModelScene.instantiate()
	_viewport.add_child(_model)
	_player = _model.get_node("AnimationPlayer")
	_skeleton = _model.get_node("Humanoid/Skeleton3D")
	# Root骨の水平移動は抽出して捨て、原点固定で再生する。
	_player.root_motion_track = NodePath("Humanoid/Skeleton3D:Root")
	_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL

	_character = CharacterScene.instantiate()
	_character_skeleton = _character.get_node("Visual/gray_humanoid/Humanoid/Skeleton3D")
	_viewport.add_child(_character)
	_character.visible = false
	_character.set_physics_process(false)

	_camera = Camera3D.new()
	_camera.fov = 50.0
	_viewport.add_child(_camera)
	_camera.current = true
	_update_camera(Vector3.ZERO)

	var layer := CanvasLayer.new()
	_viewport.add_child(layer)
	_label = Label.new()
	_label.position = Vector2(16, 12)
	_label.add_theme_font_size_override("font_size", 26)
	_label.add_theme_color_override("font_color", Color.WHITE)
	_label.add_theme_color_override("font_shadow_color", Color.BLACK)
	_label.add_theme_constant_override("shadow_offset_x", 1)
	_label.add_theme_constant_override("shadow_offset_y", 1)
	var plate := StyleBoxFlat.new()
	plate.bg_color = Color(0, 0, 0, 0.45)
	plate.content_margin_left = 10
	plate.content_margin_right = 10
	plate.content_margin_top = 6
	plate.content_margin_bottom = 6
	_label.add_theme_stylebox_override("normal", plate)
	layer.add_child(_label)

	var credit := Label.new()
	credit.text = "100STYLE (CC BY 4.0)"
	credit.add_theme_font_size_override("font_size", 16)
	credit.add_theme_color_override("font_color", Color.WHITE)
	credit.add_theme_color_override("font_shadow_color", Color.BLACK)
	credit.add_theme_constant_override("shadow_offset_x", 1)
	credit.add_theme_constant_override("shadow_offset_y", 1)
	credit.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	credit.position = Vector2(-196, -32)
	layer.add_child(credit)
