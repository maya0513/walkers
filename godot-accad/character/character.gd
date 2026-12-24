class_name AccadCharacter
extends CharacterBody3D
## ACCAD の収録クリップで動くキャラクター。
##
## 通常の歩行・走行・後退・横移動は in-place クリップの速度駆動で、
## 方向転換・発進・停止は専用クリップの root 軌跡（水平移動と向きの
## 変化）で駆動する。入力とカメラは持たず、デモ側が移動方向と
## 目標速度を指示する。

const MODEL := preload("res://assets/character.glb")
const WALK_SPEED := 1.06
const RUN_SPEED := 4.42
const BACK_SPEED := 0.88
const SIDE_SPEED := 1.0
const CARRY_SPEED := 1.08
const CRAWL_SPEED := 0.21
const ACCEL := 8.0
const DECEL := 10.0
const GRAVITY := 14.0

var intent_dir := Vector3.ZERO  # ワールド空間の移動方向（水平、長さ0で停止）
var intent_speed := 0.0
var facing_lock := false
var lock_heading := 0.0
var carrying := false
var crawling := false

var heading := 0.0  # 0 で -Z 向き、Y 軸回転角
var mode := "loco"  # loco / root / action / air / crouch / lie
var current_clip := "idle"
var clip_meta := {}
var _model: Node3D
var _skeleton: Skeleton3D
var _tree: AnimationTree
var _playback: AnimationNodeStateMachinePlayback
var _action_node: AnimationNodeAnimation
var _root_clip := ""
var _root_start_pos := Vector3.ZERO
var _root_start_heading := 0.0
var _root_time := 0.0
var _pending_turn := 0.0  # 発進後に行う転換の角度差
var _action_time := 0.0
var _action_duration := 0.0
var _action_root := false
var _was_on_floor := true
var _capsule: CollisionShape3D


func _ready() -> void:
	_model = MODEL.instantiate()
	add_child(_model)
	_skeleton = _model.find_child("Skeleton3D", true, false) as Skeleton3D
	if _skeleton == null:
		# glTF のスキン名は Skeleton になる場合がある
		for node in _model.find_children("*", "Skeleton3D", true, false):
			_skeleton = node
			break
	var meta_text := FileAccess.get_file_as_string("res://assets/clips.json")
	clip_meta = JSON.parse_string(meta_text)["clips"]
	_capsule = CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 1.8
	_capsule.shape = shape
	_capsule.position.y = 0.9
	add_child(_capsule)
	_build_animation_tree()
	floor_snap_length = 0.4
	floor_max_angle = deg_to_rad(50.0)


func _build_animation_tree() -> void:
	var player := _model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	for clip_name in clip_meta:
		var anim := player.get_animation(clip_name)
		if anim != null and clip_meta[clip_name]["mode"] == "loop":
			anim.loop_mode = Animation.LOOP_LINEAR
	var machine := AnimationNodeStateMachine.new()
	# 速度ブレンド（待機・歩行・走行）
	var blend := AnimationNodeBlendSpace1D.new()
	blend.min_space = 0.0
	blend.max_space = RUN_SPEED
	blend.snap = 0.01
	for pair in [["idle", 0.0], ["walk", WALK_SPEED], ["run", RUN_SPEED]]:
		var node := AnimationNodeAnimation.new()
		node.animation = pair[0]
		blend.add_blend_point(node, pair[1], -1, pair[0])
	machine.add_node("loco", blend, Vector2(0, 0))
	var states := [
		"walk_back", "side_left", "side_right", "carry_walk", "crawl",
		"start_walk", "stop_walk", "walk_to_run", "run_to_walk", "stop_run",
		"turn_left_45", "turn_right_45", "turn_left_90", "turn_right_90",
		"turn_left_135", "turn_right_135", "turn_180",
		"run_turn_left_90", "run_turn_right_90",
		"crouch_hold", "lie", "put_down", "hop",
	]
	var y := 80.0
	for state in states:
		var node := AnimationNodeAnimation.new()
		node.animation = state
		machine.add_node(state, node, Vector2(200, y))
		y += 40.0
	_action_node = AnimationNodeAnimation.new()
	_action_node.animation = "idle"
	machine.add_node("action", _action_node, Vector2(400, 0))
	var all_states := ["loco", "action"] + states
	for from_state in all_states:
		for to_state in all_states:
			if from_state != to_state:
				var transition := AnimationNodeStateMachineTransition.new()
				transition.xfade_time = 0.18
				machine.add_transition(from_state, to_state, transition)
	_tree = AnimationTree.new()
	add_child(_tree)
	_tree.tree_root = machine
	_tree.anim_player = _tree.get_path_to(player)
	_tree.root_node = _tree.get_path_to(_model)
	_tree.active = true
	_playback = _tree.get("parameters/playback")


func forward() -> Vector3:
	return Vector3(-sin(heading), 0.0, -cos(heading))


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func ankle_position(side: String) -> Vector3:
	if _skeleton == null:
		return global_position
	var idx := _skeleton.find_bone(side + "Foot")
	if idx < 0:
		return global_position
	var pose := _skeleton.get_bone_global_pose(idx)
	return _skeleton.global_transform * pose.origin


func play_action(clip_name: String, use_root := false) -> void:
	if not clip_meta.has(clip_name):
		return
	_action_node.animation = clip_name
	current_clip = clip_name
	mode = "action"
	_action_time = 0.0
	_action_duration = clip_meta[clip_name]["duration"]
	_action_root = use_root and clip_meta[clip_name]["mode"] == "root"
	if _action_root:
		_begin_root(clip_name)
	_playback.travel("action")


func set_crouch(on: bool) -> void:
	if on and mode == "loco":
		play_action("crouch_down")
		mode = "crouch_down"
	elif not on and mode == "crouch":
		play_action("crouch_up")
		mode = "crouch_up"


func set_lie(on: bool) -> void:
	if on and mode == "crouch":
		play_action("crouch_to_lie")
		mode = "lie_down"
	elif not on and mode == "lie":
		play_action("lie_to_crouch")
		mode = "lie_up"


func jump() -> void:
	if is_on_floor() and mode == "loco":
		velocity.y = 4.4
		mode = "air"
		current_clip = "hop"
		_playback.travel("hop")


func _begin_root(clip_name: String) -> void:
	_root_clip = clip_name
	_root_start_pos = global_position
	_root_start_heading = heading
	_root_time = 0.0


func _play_root(clip_name: String) -> void:
	current_clip = clip_name
	mode = "root"
	_begin_root(clip_name)
	_playback.travel(clip_name)


func _trajectory_at(clip_name: String, t: float) -> Vector3:
	# 戻り値は (局所X, 局所Z, 向きの変化)
	var traj: Array = clip_meta[clip_name]["trajectory"]
	if traj.is_empty():
		return Vector3.ZERO
	if t <= 0.0:
		var first: Array = traj[0]
		return Vector3(first[1], first[2], first[3])
	for i in range(1, traj.size()):
		if traj[i][0] >= t:
			var a: Array = traj[i - 1]
			var b: Array = traj[i]
			var span: float = max(b[0] - a[0], 0.0001)
			var f: float = clamp((t - a[0]) / span, 0.0, 1.0)
			return Vector3(
				lerp(a[1], b[1], f), lerp(a[2], b[2], f), lerp(a[3], b[3], f)
			)
	var last: Array = traj[traj.size() - 1]
	return Vector3(last[1], last[2], last[3])


func _apply_root_motion(delta: float) -> bool:
	# root 軌跡で位置と向きを駆動する。クリップ終了で true を返す
	_root_time += delta
	var duration: float = clip_meta[_root_clip]["duration"]
	var sample := _trajectory_at(_root_clip, min(_root_time, duration))
	var local := Vector3(sample.x, 0.0, sample.y)
	var world := Basis(Vector3.UP, _root_start_heading) * local
	var target := _root_start_pos + world
	var to_target := target - global_position
	to_target.y = 0.0
	velocity.x = to_target.x / delta
	velocity.z = to_target.z / delta
	heading = _root_start_heading + sample.z
	if _root_time >= duration:
		# 終端速度を軌跡の末尾から引き継ぐ
		var before := _trajectory_at(_root_clip, max(duration - 0.2, 0.0))
		var end_local := Vector3(sample.x - before.x, 0.0, sample.y - before.y)
		var end_world := Basis(Vector3.UP, _root_start_heading) * end_local
		velocity.x = end_world.x / 0.2
		velocity.z = end_world.z / 0.2
		return true
	return false


func _turn_clip_for(diff: float, speed: float) -> String:
	var deg := rad_to_deg(diff)
	var side := "left" if deg > 0.0 else "right"
	var mag := absf(deg)
	if speed > 2.5:
		return "run_turn_" + side + "_90"
	if mag > 155.0:
		return "turn_180"
	if mag > 112.0:
		return "turn_" + side + "_135"
	if mag > 67.0:
		return "turn_" + side + "_90"
	return "turn_" + side + "_45"


func _desired_heading() -> float:
	return atan2(-intent_dir.x, -intent_dir.z)


func _angle_diff(a: float, b: float) -> float:
	return wrapf(a - b, -PI, PI)


func _physics_process(delta: float) -> void:
	var speed := horizontal_speed()
	match mode:
		"root":
			if _apply_root_motion(delta):
				mode = "loco"
				if absf(_pending_turn) > deg_to_rad(50.0) and intent_speed > 0.0:
					var diff := _angle_diff(_desired_heading(), heading)
					_pending_turn = 0.0
					if absf(diff) > deg_to_rad(50.0):
						_play_root(_turn_clip_for(diff, max(horizontal_speed(), 0.8)))
		"action", "crouch_down", "crouch_up", "lie_down", "lie_up":
			_action_time += delta
			if _action_root:
				_apply_root_motion(delta)
			else:
				velocity.x = move_toward(velocity.x, 0.0, DECEL * delta)
				velocity.z = move_toward(velocity.z, 0.0, DECEL * delta)
			if _action_time >= _action_duration:
				match mode:
					"crouch_down":
						mode = "crouch"
						current_clip = "crouch_hold"
						_playback.travel("crouch_hold")
					"lie_down":
						mode = "lie"
						current_clip = "lie"
						_playback.travel("lie")
					"lie_up":
						mode = "crouch"
						current_clip = "crouch_hold"
						_playback.travel("crouch_hold")
					_:
						mode = "loco"
		"crouch", "lie":
			velocity.x = move_toward(velocity.x, 0.0, DECEL * delta)
			velocity.z = move_toward(velocity.z, 0.0, DECEL * delta)
		"air":
			pass
		_:
			_locomotion(delta, speed)
	# 重力と移動
	if is_on_floor():
		if velocity.y < 0.0:
			velocity.y = -0.5
		if mode == "air" and _was_on_floor == false:
			mode = "loco"
	else:
		velocity.y -= GRAVITY * delta
	_was_on_floor = is_on_floor()
	move_and_slide()
	_model.rotation.y = heading
	# しゃがみ・横たわりでは衝突形状を低くする
	var target_height := 1.8
	if mode in ["crouch", "crouch_down", "lie", "lie_down"]:
		target_height = 1.0
	var shape := _capsule.shape as CapsuleShape3D
	shape.height = move_toward(shape.height, target_height, 3.0 * delta)
	_capsule.position.y = shape.height / 2.0


func _locomotion(delta: float, speed: float) -> void:
	if intent_speed <= 0.01 or intent_dir.length() < 0.01:
		# 停止: 速度に応じて専用クリップを使う
		if speed > 2.5:
			_play_root("stop_run")
			return
		if speed > 0.45:
			_play_root("stop_walk")
			return
		velocity.x = move_toward(velocity.x, 0.0, DECEL * delta)
		velocity.z = move_toward(velocity.z, 0.0, DECEL * delta)
		_set_loco_blend(horizontal_speed())
		return
	var desired := intent_dir.normalized() * intent_speed
	if facing_lock:
		heading = rotate_toward(heading, lock_heading, deg_to_rad(240.0) * delta)
		velocity.x = move_toward(velocity.x, desired.x, ACCEL * delta)
		velocity.z = move_toward(velocity.z, desired.z, ACCEL * delta)
		_set_directional_clip()
		return
	var diff := _angle_diff(_desired_heading(), heading)
	if speed < 0.2:
		# 発進: 向きが大きく違う場合はまず発進し、続けて転換する
		if absf(diff) > deg_to_rad(50.0):
			_pending_turn = diff
		else:
			heading = _desired_heading()
		_play_root("start_walk")
		return
	if absf(diff) > deg_to_rad(55.0) and speed < 1.8:
		_play_root(_turn_clip_for(diff, speed))
		return
	if absf(diff) > deg_to_rad(70.0) and speed >= 2.5:
		_play_root(_turn_clip_for(diff, speed))
		return
	# 歩行と走行の間の遷移クリップ
	if intent_speed > 2.5 and speed > 0.7 and speed < 1.8:
		_play_root("walk_to_run")
		return
	if intent_speed < 1.8 and speed > 2.5:
		_play_root("run_to_walk")
		return
	# 通常の速度駆動。小さい角度差は向きの追従で吸収する
	var turn_rate := deg_to_rad(200.0) if speed < 1.8 else deg_to_rad(120.0)
	heading = rotate_toward(heading, _desired_heading(), turn_rate * delta)
	var accel := ACCEL if desired.length() > speed else DECEL
	velocity.x = move_toward(velocity.x, desired.x, accel * delta)
	velocity.z = move_toward(velocity.z, desired.z, accel * delta)
	if carrying:
		_travel("carry_walk")
	elif crawling:
		_travel("crawl")
	else:
		_set_loco_blend(horizontal_speed())


func _set_loco_blend(speed: float) -> void:
	_travel("loco")
	_tree.set("parameters/loco/blend_position", clamp(speed, 0.0, RUN_SPEED))
	current_clip = "loco"


func _set_directional_clip() -> void:
	var local := Basis(Vector3.UP, -heading) * intent_dir.normalized()
	if crawling:
		_travel("crawl")
	elif carrying:
		_travel("carry_walk")
	elif local.z > 0.6:
		_travel("walk_back")
	elif local.x < -0.6:
		_travel("side_left")
	elif local.x > 0.6:
		_travel("side_right")
	else:
		_set_loco_blend(horizontal_speed())


func _travel(state: String) -> void:
	if _playback.get_current_node() != state:
		_playback.travel(state)
	if state != "loco":
		current_clip = state
