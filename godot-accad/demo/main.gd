extends Node3D
## 評価コース兼デモ。
##
## 通常起動は自由操作。--replay で固定60fpsの入力再生と共通定義の
## 計測、--preview で代表カット撮影、--gallery で日常動作の撮影を行う。
## 撮影は SubViewport の強制描画で行い、画面の状態に依存しない。

const CharacterScene := preload("res://character/character.gd")

var character: AccadCharacter
var camera: Camera3D
var label: Label
var box_prop: MeshInstance3D
var mode := "demo"
var camera_kind := "diag"
var capture_dir := ""
var capture_stride := 1
var frame := 0
var time := 0.0
var phase := 0
var phase_time := 0.0
var samples: Array = []
var marks := {}
var gallery_index := 0
var gallery_time := 0.0
var cam_yaw := 0.0
var cam_pitch := 0.35
var viewport: SubViewport

const GALLERY := [
	["idle", "待機", 3.0, false],
	["talk", "話す待機", 6.0, false],
	["wait", "待つ", 5.0, false],
	["look", "見回す", 6.0, false],
	["start_walk", "発進（歩行）", 0.0, true],
	["turn_left_90", "左90度転換", 0.0, true],
	["turn_right_90", "右90度転換", 0.0, true],
	["turn_180", "180度転換", 0.0, true],
	["stop_walk", "停止（歩行から）", 0.0, true],
	["pick_up", "箱を拾う", 0.0, false],
	["lift_box", "箱を持ち上げる", 0.0, false],
	["walk_to_pick_up", "歩いて箱を拾う", 0.0, true],
	["put_down", "箱を置く", 0.0, true],
	["crouch_down", "しゃがむ", 0.0, false],
	["crouch_to_lie", "横になる", 0.0, false],
	["lie", "横たわる", 3.0, false],
	["lie_to_crouch", "起き上がる", 0.0, false],
	["crawl", "這う", 4.0, false],
	["hop", "跳躍", 0.0, true],
	["leap", "跳び越え", 0.0, true],
	["skip", "スキップ", 0.0, true],
	["swing", "腕を振る", 5.0, false],
	["urban", "街での待機", 5.0, false],
	["cartwheel", "側転", 0.0, true],
]


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg == "--replay":
			mode = "replay"
		elif arg == "--preview":
			mode = "preview"
		elif arg == "--gallery":
			mode = "gallery"
		elif arg.begins_with("--camera="):
			camera_kind = arg.trim_prefix("--camera=")
		elif arg.begins_with("--capture="):
			capture_dir = arg.trim_prefix("--capture=")
		elif arg.begins_with("--capture-stride="):
			capture_stride = int(arg.trim_prefix("--capture-stride="))
	var world_root: Node = self
	if capture_dir != "":
		viewport = SubViewport.new()
		viewport.size = Vector2i(960, 540)
		viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(viewport)
		world_root = viewport
	_build_world(world_root)
	character = CharacterScene.new()
	character.position = Vector3(0, 0.05, 8)
	world_root.add_child(character)
	camera = Camera3D.new()
	camera.fov = 50.0
	world_root.add_child(camera)
	label = Label.new()
	# 空テキストで作るため、位置と矩形を明示しないと後から入れた
	# テキストが矩形で切れる。固定矩形＋切り取り無効で全モード共通にする。
	label.position = Vector2(24, 18)
	label.size = Vector2(880, 96)
	label.clip_text = false
	label.add_theme_font_size_override("font_size", 28)
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	if capture_dir != "":
		viewport.add_child(label)
	else:
		add_child(label)
	if mode == "gallery":
		character.position = Vector3(0, 0.05, 0)
		_start_gallery_item()
	_update_camera()


func _build_world(root: Node) -> void:
	var env := WorldEnvironment.new()
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.62, 0.72, 0.82)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.75, 0.78, 0.82)
	environment.ambient_light_energy = 0.9
	env.environment = environment
	root.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	root.add_child(sun)
	# 地面（2m間隔の目印付き）
	_add_box(root, Vector3(0, -0.05, -20), Vector3(90, 0.1, 130), Color(0.55, 0.58, 0.55))
	for i in range(-10, 11):
		_add_box(root, Vector3(i * 4.0, 0.005, -20), Vector3(0.04, 0.01, 130), Color(0.48, 0.51, 0.48), false)
	for i in range(-15, 11):
		_add_box(root, Vector3(0, 0.005, i * 4.0), Vector3(90, 0.01, 0.04), Color(0.48, 0.51, 0.48), false)
	# 坂・台・階段（+X方向、高さ0.64m、z=-14）
	var slope := _add_box(root, Vector3(2.8, 0.27, -14), Vector3(2.8, 0.12, 3.0), Color(0.62, 0.55, 0.45))
	slope.rotation.z = atan(0.25)
	_add_box(root, Vector3(5.0, 0.32, -14), Vector3(1.8, 0.64, 3.0), Color(0.58, 0.52, 0.44))
	for i in range(4):
		var h := 0.64 - 0.16 * (i + 1)
		_add_box(
			root,
			Vector3(6.1 + i * 0.4, h / 2.0, -14),
			Vector3(0.4, max(h, 0.02), 3.0),
			Color(0.52, 0.48, 0.42)
		)
	# 椅子と机（日常動作の目印）
	_add_box(root, Vector3(-3, 0.23, 4), Vector3(0.45, 0.06, 0.45), Color(0.45, 0.32, 0.2))
	_add_box(root, Vector3(-3, 0.55, 4.24), Vector3(0.45, 0.7, 0.05), Color(0.45, 0.32, 0.2))
	for dx in [-0.18, 0.18]:
		for dz in [-0.18, 0.18]:
			_add_box(root, Vector3(-3 + dx, 0.11, 4 + dz), Vector3(0.05, 0.22, 0.05), Color(0.4, 0.28, 0.18))
	_add_box(root, Vector3(3, 0.37, 4), Vector3(1.4, 0.06, 0.7), Color(0.5, 0.38, 0.26))
	# 運搬用の箱
	box_prop = _add_box(root, Vector3(0, 0.2, 6.2), Vector3(0.4, 0.4, 0.4), Color(0.72, 0.55, 0.32), false)


func _add_box(
	root: Node, pos: Vector3, size: Vector3, color: Color, collide := true
) -> MeshInstance3D:
	var mesh_instance := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	box.material = material
	mesh_instance.mesh = box
	mesh_instance.position = pos
	root.add_child(mesh_instance)
	if collide:
		var body := StaticBody3D.new()
		var shape_node := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		shape_node.shape = shape
		body.add_child(shape_node)
		mesh_instance.add_child(body)
	return mesh_instance


func _update_camera() -> void:
	var target := character.global_position + Vector3(0, 1.1, 0)
	if mode == "demo":
		var offset := Vector3(
			sin(cam_yaw) * cos(cam_pitch), sin(cam_pitch), cos(cam_yaw) * cos(cam_pitch)
		) * 6.0
		camera.global_position = target + offset
		camera.look_at(target)
		return
	# 局所逸脱: 規約の距離約5.5mでは体が画面高さの約3割しかなく
	# 歩容が読めないため、方位・仰角とFOV・注視点は規約どおりのまま
	# 距離だけ約0.65倍（約3.6m、占有率約5割）に寄せる。
	var offset := Vector3(2.5, 0.85, 2.5)
	if camera_kind == "front":
		offset = Vector3(0, 0.3, -3.6)
	elif camera_kind == "side":
		offset = Vector3(3.6, 0.3, 0)
	camera.global_position = target + offset
	camera.look_at(target)


func _physics_process(delta: float) -> void:
	frame += 1
	time += delta
	phase_time += delta
	match mode:
		"replay":
			_replay_step(delta)
		"preview":
			_preview_step(delta)
		"gallery":
			_gallery_step(delta)
		_:
			_demo_step(delta)
	_update_camera()
	_update_box()
	if capture_dir != "" and frame % capture_stride == 0:
		_capture_frame()


func _capture_frame() -> void:
	RenderingServer.force_draw(false)
	var image := viewport.get_texture().get_image()
	var index := frame / capture_stride
	image.save_jpg("%s/frame%08d.jpg" % [capture_dir, index], 0.88)


func _update_box() -> void:
	if character.carrying:
		var front := character.global_position + character.forward() * 0.42
		box_prop.global_position = front + Vector3(0, 0.95, 0)
		box_prop.rotation.y = character.heading


func _set_intent(dir: Vector3, speed: float, lock := false) -> void:
	character.intent_dir = dir
	character.intent_speed = speed
	character.facing_lock = lock
	if lock:
		character.lock_heading = character.heading


func _next_phase() -> void:
	if mode in ["replay", "preview"]:
		print("phase ", phase, " -> ", phase + 1, " t=", snappedf(time, 0.01), " pos=", character.global_position, " clip=", character.current_clip)
	phase += 1
	phase_time = 0.0
	marks["phase_%d_time" % phase] = time
	marks["phase_%d_pos" % phase] = character.global_position


# ---------- 入力再生と計測 ----------
func _replay_step(delta: float) -> void:
	samples.append(
		{
			"t": time,
			"phase": phase,
			"pos": character.global_position,
			"speed": character.horizontal_speed(),
			"heading": character.heading,
			"ankle_l": character.ankle_position("Left"),
			"ankle_r": character.ankle_position("Right"),
			"floor": character.is_on_floor(),
		}
	)
	match phase:
		0:  # 待機
			_set_intent(Vector3.ZERO, 0)
			if phase_time >= 3.0:
				_next_phase()
		1:  # 歩行
			_set_intent(Vector3(0, 0, -1), AccadCharacter.WALK_SPEED)
			if phase_time >= 7.0:
				_next_phase()
		2:  # 走行
			_set_intent(Vector3(0, 0, -1), AccadCharacter.RUN_SPEED)
			if phase_time >= 6.0:
				_next_phase()
		3:  # 停止
			_set_intent(Vector3.ZERO, 0)
			if phase_time >= 3.5:
				_next_phase()
		4:  # 歩行再開
			_set_intent(Vector3(0, 0, -1), AccadCharacter.WALK_SPEED)
			if phase_time >= 3.5:
				_next_phase()
		5:  # 90度転換（歩行中）
			_set_intent(Vector3(1, 0, 0), AccadCharacter.WALK_SPEED)
			if phase_time >= 4.0:
				_next_phase()
		6:  # 180度転換（歩行中）
			_set_intent(Vector3(-1, 0, 0), AccadCharacter.WALK_SPEED)
			if phase_time >= 5.0:
				_next_phase()
		7:  # 停止
			_set_intent(Vector3.ZERO, 0)
			if phase_time >= 2.5:
				_next_phase()
		8:  # 後退（向き固定）
			_set_intent(-character.forward(), AccadCharacter.BACK_SPEED, true)
			if phase_time >= 4.0:
				_next_phase()
		9:  # 横移動（向き固定）
			var left := Vector3(character.forward().z, 0, -character.forward().x)
			_set_intent(left, AccadCharacter.SIDE_SPEED, true)
			if phase_time >= 4.0:
				_next_phase()
		10:  # 坂の入口へ移動
			if _steer_to(Vector3(-2.0, 0, -14), AccadCharacter.WALK_SPEED) or phase_time > 25.0:
				_next_phase()
		11:  # 坂・台・階段
			_steer_to(Vector3(9.0, 0, -14), AccadCharacter.WALK_SPEED)
			if character.global_position.x > 8.2 or phase_time > 22.0:
				marks["stairs_done"] = character.global_position.x > 8.2
				_next_phase()
		12:  # 停止
			_set_intent(Vector3.ZERO, 0)
			if phase_time >= 2.0:
				_next_phase()
		13:  # 箱を拾う
			_set_intent(Vector3.ZERO, 0)
			if phase_time < delta * 1.5:
				box_prop.global_position = (
					character.global_position + character.forward() * 0.6 + Vector3(0, 0.2, 0)
				)
				character.play_action("pick_up")
			if phase_time >= 4.2:
				character.carrying = true
				_next_phase()
		14:  # 運搬歩行
			_set_intent(character.forward(), AccadCharacter.CARRY_SPEED)
			if phase_time >= 3.5:
				_next_phase()
		15:  # 箱を置く
			_set_intent(Vector3.ZERO, 0)
			if phase_time < delta * 1.5:
				character.carrying = false
				character.play_action("put_down", true)
			if phase_time >= 3.7:
				_next_phase()
		16:  # ジャンプ
			_set_intent(character.forward(), AccadCharacter.WALK_SPEED)
			if phase_time >= 1.0 and phase_time < 1.0 + delta * 1.5:
				character.jump()
			if phase_time >= 3.0:
				marks["jump_done"] = true
				_next_phase()
		17:  # しゃがむ
			_set_intent(Vector3.ZERO, 0)
			if phase_time < delta * 1.5:
				character.set_crouch(true)
			if phase_time >= 3.5:
				_next_phase()
		18:  # 立つ
			if phase_time < delta * 1.5:
				character.set_crouch(false)
			if phase_time >= 3.0:
				_next_phase()
		_:
			_finish_replay()


func _steer_to(target: Vector3, speed: float) -> bool:
	var to := target - character.global_position
	to.y = 0
	if to.length() < 0.5:
		_set_intent(Vector3.ZERO, 0)
		return true
	_set_intent(to.normalized(), speed)
	return false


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
	return sorted[min(int(sorted.size() * ratio), sorted.size() - 1)]


func _foot_slip(phase_id: int, target_speed: float, h0: float) -> Dictionary:
	var phase_start: float = marks["phase_%d_time" % phase_id]
	var speeds: Array = []
	for i in range(1, samples.size()):
		var s: Dictionary = samples[i]
		var prev: Dictionary = samples[i - 1]
		if s["phase"] != phase_id:
			continue
		if s["t"] - phase_start < 1.0:
			continue
		if absf(s["speed"] - target_speed) > target_speed * 0.05:
			continue
		if not s["floor"]:
			continue
		var dt: float = s["t"] - prev["t"]
		for key in ["ankle_l", "ankle_r"]:
			var ankle: Vector3 = s[key]
			if ankle.y <= h0 + 0.03:
				var before: Vector3 = prev[key]
				var horizontal := Vector2(ankle.x - before.x, ankle.z - before.z)
				speeds.append(horizontal.length() / dt)
	return {
		"median": _median(speeds),
		"p90": _percentile(speeds, 0.9),
		"samples": speeds.size(),
	}


func _real_speed(phase_id: int) -> float:
	var phase_start: float = marks["phase_%d_time" % phase_id]
	var first: Dictionary = {}
	var last: Dictionary = {}
	for s in samples:
		if s["phase"] == phase_id and s["t"] - phase_start >= 1.0:
			if first.is_empty():
				first = s
			last = s
	if first.is_empty() or last["t"] <= first["t"]:
		return 0.0
	var disp: Vector3 = last["pos"] - first["pos"]
	disp.y = 0
	return disp.length() / (last["t"] - first["t"])


func _response(phase_id: int, target: float, ratio: float) -> float:
	var phase_start: float = marks["phase_%d_time" % phase_id]
	for s in samples:
		if s["phase"] == phase_id and s["speed"] >= target * ratio:
			return s["t"] - phase_start
	return -1.0


func _turn_time(phase_id: int, desired_heading: float) -> float:
	var phase_start: float = marks["phase_%d_time" % phase_id]
	for s in samples:
		if s["phase"] != phase_id:
			continue
		if absf(wrapf(s["heading"] - desired_heading, -PI, PI)) < deg_to_rad(10.0):
			return s["t"] - phase_start
	return -1.0


func _finish_replay() -> void:
	# 待機区間の足首高さで較正
	var heights: Array = []
	for s in samples:
		if s["phase"] == 0 and s["t"] > 0.5:
			heights.append(s["ankle_l"].y)
			heights.append(s["ankle_r"].y)
	var h0 := _median(heights)
	var walk_slip := _foot_slip(1, AccadCharacter.WALK_SPEED, h0)
	var run_slip := _foot_slip(2, AccadCharacter.RUN_SPEED, h0)
	var walk_real := _real_speed(1)
	var run_real := _real_speed(2)
	# 停止（走行から）: phase 3 の開始から速度が落ち着くまで
	var stop_start: float = marks["phase_3_time"]
	var stop_pos: Vector3 = marks["phase_3_pos"]
	var stop_time := -1.0
	var stop_distance := -1.0
	var below_since := -1.0
	for s in samples:
		if s["phase"] != 3:
			continue
		if s["speed"] < 0.05:
			if below_since < 0.0:
				below_since = s["t"]
			if s["t"] - below_since >= 0.25:
				stop_time = below_since - stop_start
				var disp: Vector3 = s["pos"] - stop_pos
				disp.y = 0
				stop_distance = disp.length()
				break
		else:
			below_since = -1.0
	var summary := {
		"implementation": "godot-accad",
		"walk_target": AccadCharacter.WALK_SPEED,
		"walk_real": snappedf(walk_real, 0.001),
		"walk_speed_error_pct": snappedf(
			(walk_real / AccadCharacter.WALK_SPEED - 1.0) * 100.0, 1
		),
		"run_target": AccadCharacter.RUN_SPEED,
		"run_real": snappedf(run_real, 0.001),
		"run_speed_error_pct": snappedf(
			(run_real / AccadCharacter.RUN_SPEED - 1.0) * 100.0, 1
		),
		"h0": snappedf(h0, 0.001),
		"foot_slip_walk_median": snappedf(walk_slip["median"], 0.001),
		"foot_slip_walk_p90": snappedf(walk_slip["p90"], 0.001),
		"foot_slip_walk_ratio": snappedf(walk_slip["median"] / max(walk_real, 0.01), 0.001),
		"foot_slip_walk_samples": walk_slip["samples"],
		"foot_slip_run_median": snappedf(run_slip["median"], 0.001),
		"foot_slip_run_p90": snappedf(run_slip["p90"], 0.001),
		"foot_slip_run_ratio": snappedf(run_slip["median"] / max(run_real, 0.01), 0.001),
		"foot_slip_run_samples": run_slip["samples"],
		"response_walk_t50": snappedf(_response(1, AccadCharacter.WALK_SPEED, 0.5), 0.001),
		"response_walk_t90": snappedf(_response(1, AccadCharacter.WALK_SPEED, 0.9), 0.001),
		"response_run_t50": snappedf(_response(2, AccadCharacter.RUN_SPEED, 0.5), 0.001),
		"response_run_t90": snappedf(_response(2, AccadCharacter.RUN_SPEED, 0.9), 0.001),
		"accel": AccadCharacter.ACCEL,
		"decel": AccadCharacter.DECEL,
		"stop_time": snappedf(stop_time, 0.001),
		"stop_distance": snappedf(stop_distance, 0.001),
		"turn90_time": snappedf(_turn_time(5, -PI / 2.0), 0.001),
		"turn180_time": snappedf(_turn_time(6, PI / 2.0), 0.001),
		"stairs_done": marks.get("stairs_done", false),
		"jump_done": marks.get("jump_done", false),
		"final_pos": [
			snappedf(character.global_position.x, 0.01),
			snappedf(character.global_position.y, 0.01),
			snappedf(character.global_position.z, 0.01),
		],
	}
	print("EVAL_SUMMARY ", JSON.stringify(summary))
	get_tree().quit()


# ---------- 代表カット ----------
func _preview_step(_delta: float) -> void:
	match phase:
		0:
			_set_intent(Vector3.ZERO, 0)
			if phase_time >= 1.5:
				_next_phase()
		1:
			_set_intent(Vector3(0, 0, -1), AccadCharacter.WALK_SPEED)
			if phase_time >= 4.0:
				_next_phase()
		2:
			_set_intent(Vector3(0, 0, -1), AccadCharacter.RUN_SPEED)
			if phase_time >= 2.2:
				_next_phase()
		3:
			_set_intent(Vector3.ZERO, 0)
			if phase_time >= 3.2:
				_next_phase()
		4:  # 90度転換して坂の入口へ
			if _steer_to(Vector3(-2.0, 0, -14), AccadCharacter.WALK_SPEED) or phase_time > 25.0:
				_next_phase()
		5:  # 坂・台・階段
			_steer_to(Vector3(9.0, 0, -14), AccadCharacter.WALK_SPEED)
			if character.global_position.x > 8.5 or phase_time > 22.0:
				_next_phase()
		6:
			_set_intent(Vector3.ZERO, 0)
			if phase_time >= 1.5:
				# 区間開始時刻をsummaryへ転記できるよう1行で出す
				var names := ["待機", "歩行", "走行", "停止", "90度転換と坂入口への歩行", "坂・台・階段", "終了待機"]
				var starts := [0.0]
				for i in range(1, 7):
					starts.append(snappedf(marks.get("phase_%d_time" % i, -1.0), 0.01))
				print("PREVIEW_SEGMENTS ", JSON.stringify({"names": names, "starts": starts, "duration": snappedf(time, 0.01)}))
				get_tree().quit()


# ---------- ギャラリー ----------
func _start_gallery_item() -> void:
	if gallery_index >= GALLERY.size():
		get_tree().quit()
		return
	var item: Array = GALLERY[gallery_index]
	character.global_position = Vector3(0, 0.05, 2)
	character.velocity = Vector3.ZERO
	character.heading = 0.0
	character.carrying = false
	character.crawling = item[0] == "crawl"
	character.intent_dir = Vector3.ZERO
	character.intent_speed = 0.0
	box_prop.global_position = Vector3(0, 0.2, 1.4)
	label.text = item[1]
	gallery_time = 0.0
	var duration: float = item[2]
	if duration <= 0.0:
		duration = character.clip_meta[item[0]]["duration"] + 0.4
	marks["gallery_duration"] = duration
	if item[0] in ["idle", "crawl", "lie"]:
		character.mode = "action"
		character.play_action(item[0])
	else:
		character.play_action(item[0], item[3])


func _gallery_step(delta: float) -> void:
	gallery_time += delta
	if gallery_time >= marks["gallery_duration"]:
		gallery_index += 1
		_start_gallery_item()


# ---------- 自由操作 ----------
func _demo_step(delta: float) -> void:
	label.text = (
		"WASD 移動 / Shift 走行 / Space 跳躍 / F 向き固定 / C しゃがみ / "
		+ "E 箱を持つ・置く / G 動作再生 / Q・R カメラ\n"
		+ "モーション: Open Motion Project by ACCAD / The Ohio State University (CC BY 3.0)"
	)
	if Input.is_key_pressed(KEY_Q):
		cam_yaw += 1.6 * delta
	if Input.is_key_pressed(KEY_R):
		cam_yaw -= 1.6 * delta
	var input_vec := Vector2.ZERO
	if Input.is_key_pressed(KEY_W):
		input_vec.y -= 1
	if Input.is_key_pressed(KEY_S):
		input_vec.y += 1
	if Input.is_key_pressed(KEY_A):
		input_vec.x -= 1
	if Input.is_key_pressed(KEY_D):
		input_vec.x += 1
	var dir := Vector3.ZERO
	if input_vec.length() > 0.01:
		var basis := Basis(Vector3.UP, cam_yaw)
		dir = (basis * Vector3(input_vec.x, 0, input_vec.y)).normalized()
	var speed := AccadCharacter.WALK_SPEED
	if Input.is_key_pressed(KEY_SHIFT):
		speed = AccadCharacter.RUN_SPEED
	if character.carrying:
		speed = AccadCharacter.CARRY_SPEED
	_set_intent(dir, speed if dir.length() > 0.01 else 0.0, Input.is_key_pressed(KEY_F))
	if Input.is_key_pressed(KEY_SPACE):
		character.jump()


func _unhandled_input(event: InputEvent) -> void:
	if mode != "demo":
		return
	if event is InputEventKey and event.pressed and not event.echo:
		match event.keycode:
			KEY_C:
				if character.mode == "crouch":
					character.set_crouch(false)
				elif character.mode == "loco":
					character.set_crouch(true)
			KEY_E:
				if character.carrying:
					character.carrying = false
					character.play_action("put_down", true)
				elif character.mode == "loco":
					character.play_action("pick_up")
					await get_tree().create_timer(4.0).timeout
					character.carrying = true
			KEY_G:
				var clips := ["talk", "wait", "look", "swing", "urban", "cartwheel", "skip"]
				character.play_action(clips[randi() % clips.size()], true)
