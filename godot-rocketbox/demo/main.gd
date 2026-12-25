extends Node3D
## 評価コース兼デモ。
## 通常起動: 自由操作。--replay: 入力再生と計測。--preview: 代表カット撮影。
## --gallery: ギャラリー撮影。--shots: 体とギャラリーの静止画撮影（目視確認用）。
## 撮影はSubViewportを強制描画してフレーム保存するため、画面の提示に依存しない。

const CharacterScene := preload("res://character/character.tscn")
const GALLERY := [
	"Idle_Listening", "Pick_Up", "Open_Door", "Rope_Pull", "Greeting", "Clapping",
	"Head_Nod", "Kneel", "Sit_Ground_Idle", "Sitting_Writing", "Sleeping", "Knock",
	"Throw_Object", "Crawl", "Swim_2", "Climb_Ladder", "Kick_Front",
	"Dance_Arm_Pump", "Death_B",
	# Zombie_Riseは開始時点で体が地面に埋まるためギャラリーから外す。
]
const NA_ACTIONS := [
	"椅子への着座・起立", "しゃがみ歩行", "運搬歩行", "押す", "専用ターン",
	"坂・階段専用クリップ", "会話中アイドル（Idle_Listeningで代用）",
]

var world_root: Node3D
var viewport: SubViewport
var character: RocketboxCharacter
var camera: Camera3D
var hud: Label
var mode := "interactive"
var camera_kind := "side"
var body_id := "female_adult_07"
var camera_yaw := 0.0
var gallery_index := -1

# 再生・撮影の進行
var segments: Array = []
var segment_index := -1
var segment_frame := 0
var frame := 0
var capture_dir := ""
var capture_index := 0
var capture_enabled := false
var capture_stride := 1
var next_capture_frame := 0
var gallery_label: Label
var gallery_props := {}
var shot_queue: Array = []
var shot_frame := 0

# 計測
var metrics := {}
var samples: Array = []
var prev_ankle := {"left": Vector3.ZERO, "right": Vector3.ZERO}
var idle_ankle_ys: Array = []
var segment_start_pos := Vector3.ZERO
var segment_start_frame := 0
var response := {}
var stop_start_pos := Vector3.ZERO
var stop_low_frames := 0
var turn_done_frame := -1


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "--replay":
			mode = "replay"
		elif arg == "--preview":
			mode = "preview"
		elif arg == "--gallery":
			mode = "gallery"
		elif arg == "--shots":
			mode = "shots"
		elif arg.begins_with("--camera="):
			camera_kind = arg.trim_prefix("--camera=")
		elif arg.begins_with("--body="):
			body_id = arg.trim_prefix("--body=")
		elif arg.begins_with("--capture="):
			capture_dir = arg.trim_prefix("--capture=")
			capture_enabled = true
		elif arg.begins_with("--capture-stride="):
			capture_stride = maxi(1, int(arg.trim_prefix("--capture-stride=")))
	if capture_enabled and mode in ["preview", "gallery", "shots"]:
		viewport = SubViewport.new()
		viewport.size = Vector2i(960, 540)
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(viewport)
		world_root = Node3D.new()
		viewport.add_child(world_root)
	else:
		world_root = self
	_build_course()
	character = CharacterScene.instantiate()
	character.body_id = body_id
	character.position = Vector3(0, 0.05, 16)
	world_root.add_child(character)
	camera = Camera3D.new()
	camera.fov = 50.0
	world_root.add_child(camera)
	camera.current = true
	if mode == "interactive":
		_build_hud()
	elif mode == "replay":
		segments = _replay_segments()
		_next_segment()
	elif mode in ["preview", "gallery"]:
		if capture_dir == "":
			capture_dir = "res://demo/output/" + mode
		DirAccess.make_dir_recursive_absolute(capture_dir if capture_dir.begins_with("/") else ProjectSettings.globalize_path(capture_dir))
		if capture_enabled:
			# 撮影は--fixed-fps 60で物理フレームごとに拾う。
			Engine.max_physics_steps_per_frame = 2
		if mode == "gallery":
			camera_kind = "diag"
			gallery_label = Label.new()
			# 左上で切れないよう余白を取り、半透明パネルに白文字で出す。
			gallery_label.position = Vector2(24, 18)
			gallery_label.add_theme_font_size_override("font_size", 30)
			gallery_label.add_theme_color_override("font_color", Color(1, 1, 1))
			var panel := StyleBoxFlat.new()
			panel.bg_color = Color(0, 0, 0, 0.55)
			panel.corner_radius_top_left = 6
			panel.corner_radius_top_right = 6
			panel.corner_radius_bottom_left = 6
			panel.corner_radius_bottom_right = 6
			panel.content_margin_left = 12
			panel.content_margin_right = 12
			panel.content_margin_top = 6
			panel.content_margin_bottom = 6
			gallery_label.add_theme_stylebox_override("normal", panel)
			viewport.add_child(gallery_label)
			segments = _gallery_segments()
		else:
			segments = _preview_segments()
		_next_segment()
	elif mode == "shots":
		if capture_dir == "":
			capture_dir = "res://demo/output/shots"
		DirAccess.make_dir_recursive_absolute(capture_dir if capture_dir.begins_with("/") else ProjectSettings.globalize_path(capture_dir))
		if capture_enabled:
			Engine.max_physics_steps_per_frame = 2
		_build_shot_queue()


func _build_course() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	# 背景と地面を中間色にして、白く霞んだ見え方と体の埋没を避ける。
	e.background_color = Color(0.68, 0.71, 0.73)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(1, 1, 1)
	e.ambient_light_energy = 0.55
	e.fog_enabled = false
	e.glow_enabled = false
	env.environment = e
	world_root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.light_energy = 1.0
	sun.shadow_enabled = true
	world_root.add_child(sun)
	_box(Vector3(2, -0.05, 2), Vector3(30, 0.1, 60), Color(0.46, 0.49, 0.52), true)
	# 進行レーンの目印（2m間隔。接地が読めるようにする）
	for i in range(-6, 9):
		_box(Vector3(0, 0.005, i * 2.0), Vector3(2.4, 0.01, 0.12), Color(0.9, 0.9, 0.9), false)
	for i in range(-1, 7):
		_box(Vector3(i * 2.0, 0.005, SLOPE_LANE_Z), Vector3(0.12, 0.01, 2.4), Color(0.9, 0.9, 0.9), false)
	_build_terrain()
	# ギャラリー用の椅子と箱
	_box(Vector3(3.2, 0.23, 14), Vector3(0.45, 0.06, 0.45), Color(0.45, 0.35, 0.25), true)
	_box(Vector3(3.2, 0.55, 14.24), Vector3(0.45, 0.6, 0.06), Color(0.45, 0.35, 0.25), false)
	_box(Vector3(-3.2, 0.2, 14), Vector3(0.4, 0.4, 0.4), Color(0.7, 0.55, 0.35), true)
	_box(Vector3(3.2, 0.37, 12.5), Vector3(1.2, 0.06, 0.7), Color(0.5, 0.4, 0.3), true)
	_build_gallery_props()


# ギャラリー動作の文脈を示す小道具。該当クリップの間だけ表示し、
# キャラクター位置へ追従させる（当たり判定なし、見た目だけ）。
func _build_gallery_props() -> void:
	var wood := Color(0.45, 0.35, 0.25)
	# 椅子と机（Sitting_Writing）。体は-Z向きのため背もたれは+Z側、机は-Z側。
	var chair := Node3D.new()
	world_root.add_child(chair)
	_box(Vector3(0, 0.43, 0.05), Vector3(0.48, 0.06, 0.45), wood, false, chair)
	_box(Vector3(0, 0.78, 0.30), Vector3(0.48, 0.66, 0.06), wood, false, chair)
	for lx in [-0.20, 0.20]:
		for lz in [-0.14, 0.24]:
			_box(Vector3(lx, 0.21, lz), Vector3(0.05, 0.42, 0.05), wood, false, chair)
	_box(Vector3(0, 0.68, -0.58), Vector3(0.95, 0.05, 0.50), Color(0.5, 0.4, 0.3), false, chair)
	for lx in [-0.42, 0.42]:
		for lz in [-0.78, -0.38]:
			_box(Vector3(lx, 0.34, lz), Vector3(0.05, 0.68, 0.05), wood, false, chair)
	gallery_props["Sitting_Writing"] = chair
	# はしご（Climb_Ladder）。正面（-Z側）に立てる。
	var ladder := Node3D.new()
	world_root.add_child(ladder)
	for lx in [-0.25, 0.25]:
		_box(Vector3(lx, 1.5, -0.38), Vector3(0.06, 3.0, 0.06), Color(0.55, 0.45, 0.32), false, ladder)
	for i in range(1, 10):
		_box(Vector3(0, i * 0.3, -0.38), Vector3(0.5, 0.05, 0.05), Color(0.6, 0.5, 0.36), false, ladder)
	gallery_props["Climb_Ladder"] = ladder
	# 水面（Swim_2）。胸〜腰の高さの半透明平面。
	var water := Node3D.new()
	world_root.add_child(water)
	var surface := _box(Vector3(0, 0.72, 0), Vector3(24, 0.04, 24),
			Color(0.18, 0.44, 0.62, 0.78), false, water)
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gallery_props["Swim_2"] = water
	for prop in gallery_props.values():
		prop.visible = false


func _update_gallery_props() -> void:
	var clip := character.gallery_clip() if character else ""
	for name in gallery_props:
		var prop: Node3D = gallery_props[name]
		prop.visible = name == clip
		if prop.visible:
			prop.global_position = Vector3(character.global_position.x, 0,
					character.global_position.z)


# 坂・台・階段は90度転換後の進行方向（+X）に置く。勾配0.2、高さ0.64mの
# 薄い板構造にし、正面・側面・斜めのどのカメラでも地形が体を隠さない。
# 階段の見た目は段、当たり判定は坂状の板。
const SLOPE_LANE_Z := 6.9
const TERRAIN_HEIGHT := 0.64


func _build_terrain() -> void:
	var slope_len := sqrt(3.2 * 3.2 + TERRAIN_HEIGHT * TERRAIN_HEIGHT)
	var angle := rad_to_deg(atan2(TERRAIN_HEIGHT, 3.2))
	# 坂: x=1.9..5.1 で高さ0..0.64。側面を地面まで下ろして浮いた板に見せない
	# （側面は見た目だけ。当たり判定は従来の板のまま）。
	var slope := _box(Vector3(3.5, TERRAIN_HEIGHT / 2.0 - 0.04, SLOPE_LANE_Z),
			Vector3(slope_len, 0.08, 2.4), Color(0.59, 0.55, 0.49), true)
	slope.rotation_degrees.z = angle
	for side in [-1.18, 1.18]:
		var skirt := _box(Vector3(3.5, TERRAIN_HEIGHT / 2.0 - 0.30, SLOPE_LANE_Z + side),
				Vector3(slope_len, 0.72, 0.04), Color(0.35, 0.33, 0.30), false)
		skirt.rotation_degrees.z = angle
	# 台: x=5.1..6.1、上面0.64。下部を塞いで立体に見せる。
	_box(Vector3(5.6, TERRAIN_HEIGHT - 0.04, SLOPE_LANE_Z),
			Vector3(1.0, 0.08, 2.4), Color(0.59, 0.55, 0.49), true)
	_box(Vector3(5.6, TERRAIN_HEIGHT / 2.0 - 0.04, SLOPE_LANE_Z),
			Vector3(0.96, TERRAIN_HEIGHT, 2.36), Color(0.40, 0.38, 0.34), false)
	# 階段: x=6.1..9.3 で高さ0.64..0。坂状の板の上に踏み面の板を並べ、
	# 各段の下部を地面まで塞ぐ。
	var ramp := _box(Vector3(7.7, TERRAIN_HEIGHT / 2.0 - 0.04, SLOPE_LANE_Z),
			Vector3(slope_len, 0.08, 2.4), Color(0.55, 0.51, 0.45), true)
	ramp.rotation_degrees.z = -angle
	for side in [-1.18, 1.18]:
		var skirt := _box(Vector3(7.7, TERRAIN_HEIGHT / 2.0 - 0.30, SLOPE_LANE_Z + side),
				Vector3(slope_len, 0.72, 0.04), Color(0.35, 0.33, 0.30), false)
		skirt.rotation_degrees.z = -angle
	for i in 6:
		var cx := 6.1 + (i + 0.5) * (3.2 / 6.0)
		var top := TERRAIN_HEIGHT - 0.2 * (cx - 6.1) + 0.03
		_box(Vector3(cx, top - 0.03, SLOPE_LANE_Z),
				Vector3(0.56, 0.06, 2.4), Color(0.63, 0.59, 0.53), false)
		_box(Vector3(cx, (top - 0.06) / 2.0, SLOPE_LANE_Z),
				Vector3(0.52, top - 0.06, 2.36), Color(0.42, 0.40, 0.36), false)


func _box(pos: Vector3, size: Vector3, color: Color, collide: bool,
		parent: Node3D = null) -> Node3D:
	var mesh_instance := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh_instance.mesh = mesh
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	if color.a < 1.0:
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh_instance.material_override = mat
	var host: Node3D = parent if parent else world_root
	if collide:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		body.add_child(shape)
		body.add_child(mesh_instance)
		body.position = pos
		host.add_child(body)
		return body
	mesh_instance.position = pos
	host.add_child(mesh_instance)
	return mesh_instance


func _build_hud() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	hud = Label.new()
	hud.position = Vector2(12, 10)
	hud.add_theme_font_size_override("font_size", 18)
	hud.add_theme_color_override("font_color", Color(0.1, 0.1, 0.1))
	layer.add_child(hud)
	_update_hud()


func _update_hud() -> void:
	if hud:
		hud.text = "%s / %s\nWASD移動 Shift走る Space跳ぶ F向き固定 Q/Eカメラ 1/2/3体 Gギャラリー" % [
			character.body_label(),
			character.gallery_clip() if character.is_gallery_playing() else "移動",
		]


func _replay_segments() -> Array:
	return [
		{"name": "idle", "frames": 120, "dir": Vector3.ZERO, "speed": 0.0},
		{"name": "walk", "frames": 360, "dir": Vector3(0, 0, -1), "speed": RocketboxCharacter.WALK_SPEED},
		{"name": "run", "frames": 360, "dir": Vector3(0, 0, -1), "speed": RocketboxCharacter.RUN_SPEED},
		{"name": "stop", "frames": 120, "dir": Vector3.ZERO, "speed": 0.0},
		{"name": "turn90", "frames": 150, "dir": Vector3(1, 0, 0), "speed": RocketboxCharacter.WALK_SPEED},
		{"name": "turn180", "frames": 150, "dir": Vector3(-1, 0, 0), "speed": RocketboxCharacter.WALK_SPEED},
		{"name": "backward", "frames": 180, "dir": Vector3(0, 0, 1), "speed": RocketboxCharacter.BACK_SPEED, "lock": true},
		{"name": "strafe", "frames": 180, "dir": Vector3(1, 0, 0), "speed": RocketboxCharacter.STRAFE_SPEED, "lock": true},
		{"name": "slope", "frames": 600, "dir": Vector3(1, 0, 0), "speed": RocketboxCharacter.WALK_SPEED,
			"teleport": Vector3(1.2, 0.05, SLOPE_LANE_Z), "until_x_above": 5.6},
		{"name": "stairs", "frames": 600, "dir": Vector3(1, 0, 0), "speed": RocketboxCharacter.WALK_SPEED,
			"teleport": Vector3(5.6, 0.7, SLOPE_LANE_Z), "until_x_above": 10.1},
		{"name": "jump", "frames": 150, "dir": Vector3.ZERO, "speed": 0.0,
			"teleport": Vector3(0, 0.05, 10), "jump": true},
		{"name": "gallery_pick_up", "frames": 200, "dir": Vector3.ZERO, "speed": 0.0, "gallery": "Pick_Up"},
		{"name": "gallery_greeting", "frames": 200, "dir": Vector3.ZERO, "speed": 0.0, "gallery": "Greeting"},
		{"name": "gallery_sit_ground", "frames": 180, "dir": Vector3.ZERO, "speed": 0.0, "gallery": "Sit_Ground_Idle"},
	]


func _preview_segments() -> Array:
	# 規約シナリオ: 待機→歩行→走行→停止→90度転換→坂→階段。
	# 坂と階段は到達位置で区間を終え、階段は降り切って平地へ出るまで撮る。
	return [
		{"name": "idle", "frames": 60, "dir": Vector3.ZERO, "speed": 0.0},
		{"name": "walk", "frames": 180, "dir": Vector3(0, 0, -1), "speed": RocketboxCharacter.WALK_SPEED},
		{"name": "run", "frames": 150, "dir": Vector3(0, 0, -1), "speed": RocketboxCharacter.RUN_SPEED},
		{"name": "stop", "frames": 60, "dir": Vector3.ZERO, "speed": 0.0},
		{"name": "turn90", "frames": 90, "dir": Vector3(1, 0, 0), "speed": RocketboxCharacter.WALK_SPEED},
		{"name": "slope", "frames": 600, "dir": Vector3(1, 0, 0), "speed": RocketboxCharacter.WALK_SPEED,
			"until_x_above": 5.6},
		{"name": "stairs", "frames": 600, "dir": Vector3(1, 0, 0), "speed": RocketboxCharacter.WALK_SPEED,
			"until_x_above": 10.1},
	]


func _gallery_segments() -> Array:
	var result: Array = []
	for clip in GALLERY:
		result.append({"name": "gallery:" + clip, "frames": 180,
				"dir": Vector3.ZERO, "speed": 0.0, "gallery": clip,
				"teleport": Vector3(0, 0.05, 10)})
	return result


func _next_segment() -> void:
	segment_index += 1
	segment_frame = 0
	if segment_index >= segments.size():
		_finish_scripted()
		return
	var seg: Dictionary = segments[segment_index]
	if seg.has("teleport"):
		character.global_position = seg["teleport"]
		character.velocity = Vector3.ZERO
	character.facing_locked = seg.get("lock", false)
	if character.facing_locked:
		character.facing_direction = Vector3(0, 0, -1)
	character.move_direction = seg["dir"]
	character.target_speed = seg["speed"]
	if seg.has("gallery"):
		character.play_gallery(seg["gallery"])
		if gallery_label:
			gallery_label.text = seg["gallery"]
	if seg.get("jump", false):
		character.jump()
	segment_start_pos = character.global_position
	segment_start_frame = frame
	turn_done_frame = -1
	stop_low_frames = 0
	if seg["name"] == "stop":
		stop_start_pos = character.global_position
	print("SEGMENT ", seg["name"], " frame=", frame, " pos=", character.global_position)


func _finish_scripted() -> void:
	if mode == "replay":
		_write_summary()
	get_tree().quit()


func _physics_process(_delta: float) -> void:
	if mode == "interactive":
		_interactive_input()
		return
	if mode == "shots":
		_shots_step()
		return
	frame += 1
	segment_frame += 1
	if segment_index < 0 or segment_index >= segments.size():
		return
	var seg: Dictionary = segments[segment_index]
	if mode == "replay":
		_collect_sample(seg)
	var done := segment_frame >= int(seg["frames"])
	if seg.has("until_x_above") and segment_frame > 30 \
			and character.global_position.x >= float(seg["until_x_above"]):
		done = true
		metrics[seg["name"] + "_completed"] = true
	if done:
		if seg.has("until_x_above") and not metrics.has(seg["name"] + "_completed"):
			metrics[seg["name"] + "_completed"] = false
		_next_segment()


func _collect_sample(seg: Dictionary) -> void:
	var left := character.ankle_global(true)
	var right := character.ankle_global(false)
	var speed := character.horizontal_speed()
	var name: String = seg["name"]
	if name == "idle" and segment_frame > 30:
		idle_ankle_ys.append(left.y)
		idle_ankle_ys.append(right.y)
	if name in ["walk", "run"]:
		var target: float = seg["speed"]
		if not response.has(name + "_50") and speed >= target * 0.5:
			response[name + "_50"] = segment_frame
		if not response.has(name + "_90") and speed >= target * 0.9:
			response[name + "_90"] = segment_frame
		if segment_frame > 60 and absf(speed - target) <= target * 0.05 and character.is_on_floor():
			var h0 := _median(idle_ankle_ys)
			for pair in [["left", left], ["right", right]]:
				var prev: Vector3 = prev_ankle[pair[0]]
				var cur: Vector3 = pair[1]
				if prev != Vector3.ZERO and cur.y <= h0 + 0.03:
					var v := Vector2(cur.x - prev.x, cur.z - prev.z).length() * 60.0
					samples.append({"segment": name, "slip": v})
		if segment_frame == 60:
			metrics[name + "_steady_start_pos"] = character.global_position
		if segment_frame == int(seg["frames"]):
			var start: Vector3 = metrics[name + "_steady_start_pos"]
			var dist := Vector2(character.global_position.x - start.x,
					character.global_position.z - start.z).length()
			var seconds := (int(seg["frames"]) - 60) / 60.0
			metrics[name + "_actual_speed"] = dist / seconds
	if name == "stop":
		if speed < 0.05:
			stop_low_frames += 1
			if stop_low_frames == 15 and not metrics.has("stop_frames"):
				metrics["stop_frames"] = segment_frame - 15
				metrics["stop_distance"] = Vector2(
						character.global_position.x - stop_start_pos.x,
						character.global_position.z - stop_start_pos.z).length()
		else:
			stop_low_frames = 0
	if name in ["turn90", "turn180"] and turn_done_frame < 0:
		var facing := Vector3(-sin(character.facing_yaw()), 0, -cos(character.facing_yaw()))
		var angle := rad_to_deg(facing.angle_to(seg["dir"]))
		if angle < 10.0:
			turn_done_frame = segment_frame
			metrics[name + "_frames"] = segment_frame
	prev_ankle["left"] = left
	prev_ankle["right"] = right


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
	return sorted[mini(sorted.size() - 1, int(sorted.size() * p))]


func _write_summary() -> void:
	var summary := {
		"implementation": "godot-rocketbox",
		"body": body_id,
		"walk_target_speed": RocketboxCharacter.WALK_SPEED,
		"run_target_speed": RocketboxCharacter.RUN_SPEED,
		"ankle_h0": _median(idle_ankle_ys),
		"na_actions": NA_ACTIONS,
	}
	for name in ["walk", "run"]:
		var slips: Array = []
		for s in samples:
			if s["segment"] == name:
				slips.append(s["slip"])
		summary[name + "_foot_slip_samples"] = slips.size()
		if slips.size() >= 100:
			summary[name + "_foot_slip_median"] = _median(slips)
			summary[name + "_foot_slip_p90"] = _percentile(slips, 0.9)
		else:
			summary[name + "_foot_slip_median"] = "計測不能（サンプル不足）"
		summary[name + "_actual_speed"] = metrics.get(name + "_actual_speed", "未計測")
		summary[name + "_response_50_frames"] = response.get(name + "_50", "未計測")
		summary[name + "_response_90_frames"] = response.get(name + "_90", "未計測")
	summary["stop_frames"] = metrics.get("stop_frames", "未計測")
	summary["stop_distance"] = metrics.get("stop_distance", "未計測")
	summary["turn90_frames"] = metrics.get("turn90_frames", "未計測")
	summary["turn180_frames"] = metrics.get("turn180_frames", "未計測")
	summary["slope_completed"] = metrics.get("slope_completed", false)
	summary["stairs_completed"] = metrics.get("stairs_completed", false)
	summary["course_completed"] = summary["slope_completed"] and summary["stairs_completed"]
	var json := JSON.stringify(summary)
	print("EVAL_SUMMARY ", json)
	var path := "res://reports/replay.json" if body_id == "female_adult_07" \
			else "res://reports/replay-" + body_id + ".json"
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(json + "\n")
	f.close()


func _process(_delta: float) -> void:
	_update_gallery_props()
	if mode in ["preview", "gallery"]:
		_update_preview_camera()
		if capture_enabled and frame >= next_capture_frame:
			# 画面の提示に依存せず、SubViewportを強制描画して保存する。
			RenderingServer.force_draw(false)
			var img := viewport.get_texture().get_image()
			img.save_png(capture_dir.path_join("frame%08d.png" % capture_index))
			capture_index += 1
			next_capture_frame = frame + capture_stride
	elif mode == "shots":
		camera_kind = "diag"
		_update_preview_camera()
	elif mode == "interactive":
		var target := character.global_position + Vector3(0, 1.1, 0)
		var offset := Vector3(sin(camera_yaw), 0, cos(camera_yaw)) * 5.5 + Vector3(0, 1.6, 0)
		camera.global_position = target + offset
		camera.look_at(target)


func _update_preview_camera() -> void:
	# 体が画面高さの4〜6割になる距離（身長1.72m、FOV50で約5割）。
	var target := character.global_position + Vector3(0, 1.1, 0)
	var offset := Vector3(3.8, 0.5, 0)
	if camera_kind == "front":
		offset = Vector3(0, 0.5, -3.8)
	elif camera_kind == "diag":
		offset = Vector3(2.7, 0.9, 2.7)
	camera.global_position = target + offset
	camera.look_at(target)


func _interactive_input() -> void:
	var input_dir := Vector2.ZERO
	if Input.is_key_pressed(KEY_A):
		input_dir.x -= 1
	if Input.is_key_pressed(KEY_D):
		input_dir.x += 1
	if Input.is_key_pressed(KEY_W):
		input_dir.y -= 1
	if Input.is_key_pressed(KEY_S):
		input_dir.y += 1
	var basis := Basis(Vector3.UP, camera_yaw)
	var dir := basis * Vector3(input_dir.x, 0, input_dir.y)
	character.move_direction = dir.normalized() if dir.length() > 0.01 else Vector3.ZERO
	character.target_speed = RocketboxCharacter.RUN_SPEED if Input.is_key_pressed(KEY_SHIFT) \
			else RocketboxCharacter.WALK_SPEED
	if Input.is_key_pressed(KEY_Q):
		camera_yaw += 0.03
	if Input.is_key_pressed(KEY_E):
		camera_yaw -= 0.03


func _unhandled_input(event: InputEvent) -> void:
	if mode != "interactive" or not (event is InputEventKey and event.pressed and not event.echo):
		return
	match event.keycode:
		KEY_SPACE:
			character.jump()
		KEY_F:
			character.facing_locked = not character.facing_locked
			character.facing_direction = Vector3(-sin(character.facing_yaw()), 0, -cos(character.facing_yaw()))
		KEY_1, KEY_2, KEY_3:
			character.set_body(RocketboxCharacter.BODY_ORDER[event.keycode - KEY_1])
		KEY_G:
			gallery_index = (gallery_index + 1) % GALLERY.size()
			character.play_gallery(GALLERY[gallery_index])
		KEY_ESCAPE:
			character.stop_gallery()
	_update_hud()


func _build_shot_queue() -> void:
	for id in RocketboxCharacter.BODY_ORDER:
		shot_queue.append({"body": id, "clip": "", "name": id + "-idle"})
		shot_queue.append({"body": id, "clip": "Walk_Female", "name": id + "-walk"})
	for clip in GALLERY:
		shot_queue.append({"body": "female_adult_07", "clip": clip, "name": "gallery-" + clip})
	_next_shot()


func _next_shot() -> void:
	if shot_queue.is_empty():
		get_tree().quit()
		return
	var shot: Dictionary = shot_queue.pop_front()
	character.global_position = Vector3(0, 0.05, 10)
	character.velocity = Vector3.ZERO
	character.move_direction = Vector3.ZERO
	character.target_speed = 0.0
	if character.body_id != shot["body"]:
		character.set_body(shot["body"])
	if shot["clip"] != "":
		character.play_gallery(shot["clip"])
	else:
		character.stop_gallery()
	shot_frame = 0
	metrics["current_shot"] = shot["name"]


func _shots_step() -> void:
	shot_frame += 1
	if shot_frame == 45:
		print("SHOT ", metrics["current_shot"])
		if capture_enabled:
			camera_kind = "diag"
			_update_preview_camera()
			RenderingServer.force_draw(false)
			var path := capture_dir.path_join(String(metrics["current_shot"]) + ".png")
			viewport.get_texture().get_image().save_png(path)
		_next_shot()
