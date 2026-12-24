extends CharacterBody3D
## KayKit Rig_Medium のマネキンとクリップで動くキャラクター。
##
## 移動は速度駆動の in-place 方式。入力とカメラは呼び出し側が受け持ち、
## ここへは「進みたい方向」と「目標速度」だけを渡す。
## 日常動作のクリップは play_sequence() で順に再生する展示用であり、
## 相互作用の実装ではない。

# 元の体は高さ約1.31mのデフォルメ体。実寸の家具や階段と並べて評価できる
# よう、表示だけを1.30倍して約1.70mに置く。体型の比率は変わらない。
const DISPLAY_SCALE := 1.30
# クリップの自然速度（表示スケール換算、推定値）。再生速度は変えない。
const WALK_SPEED := 0.96 # Walking_A
const RUN_SPEED := 2.38 # Running_A
const BACK_SPEED := 0.96 # Walking_Backwards（歩行と同程度と仮定）
const STRAFE_SPEED := 2.38 # Running_Strafe_Left / Right
const CROUCH_SPEED := 0.64 # Crouching（低速歩行と同程度と仮定）
const ACCELERATION := 6.0
const DECELERATION := 8.0
const TURN_RATE := deg_to_rad(540.0)
const JUMP_HEIGHT := 0.55
const GRAVITY := 9.8

const ASSET_SETS: Array[String] = [
	"Rig_Medium_MovementBasic",
	"Rig_Medium_MovementAdvanced",
	"Rig_Medium_General",
	"Rig_Medium_Simulation",
]
# ループさせるクリップ。これ以外は一度だけ再生する。
const LOOP_CLIPS: Array[String] = [
	"Idle_A", "Idle_B", "Walking_A", "Walking_B", "Walking_C",
	"Running_A", "Running_B", "Walking_Backwards",
	"Running_Strafe_Left", "Running_Strafe_Right",
	"Crouching", "Sneaking", "Crawling", "Jump_Idle",
	"Lie_Idle", "Sit_Chair_Idle", "Sit_Floor_Idle",
	"Cheering", "Waving", "Push_Ups", "Sit_Ups",
]

var _move_direction := Vector3.ZERO
var _target_speed := 0.0
var _crouching := false
var _facing_fixed := false
var _fixed_yaw := 0.0
var _mode := "locomotion"
var _action_queue: Array = [] # [クリップ名, 保持秒] の列
var _action_timer := 0.0
var _action_move := Vector3.ZERO
var _was_on_floor := true

var _visual: Node3D
var _player: AnimationPlayer
var _tree: AnimationTree
var _playback: AnimationNodeStateMachinePlayback
var _skeleton: Skeleton3D
var _capsule: CollisionShape3D


func _ready() -> void:
	floor_snap_length = 0.4
	_capsule = CollisionShape3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = 0.32
	shape.height = 1.6
	_capsule.shape = shape
	_capsule.position.y = 0.8
	add_child(_capsule)

	_visual = Node3D.new()
	_visual.name = "Visual"
	_visual.scale = Vector3.ONE * DISPLAY_SCALE
	add_child(_visual)

	var base_scene: PackedScene = load(
		"res://assets/Rig_Medium_MovementBasic.glb")
	var model: Node = base_scene.instantiate()
	_visual.add_child(model)
	_player = model.get_node("AnimationPlayer") as AnimationPlayer
	_skeleton = model.get_node("Rig_Medium/Skeleton3D") as Skeleton3D
	_merge_animation_sets()
	_build_animation_tree()


# 他セットのクリップを同じ AnimationPlayer へ集める。
# 全セットで骨格とトラックのパスが共通なので、そのまま再生できる。
func _merge_animation_sets() -> void:
	var library := _player.get_animation_library("")
	for set_name in ASSET_SETS.slice(1):
		var scene: PackedScene = load("res://assets/%s.glb" % set_name)
		var instance: Node = scene.instantiate()
		var other := instance.get_node("AnimationPlayer") as AnimationPlayer
		var other_library := other.get_animation_library("")
		for clip_name in other_library.get_animation_list():
			if clip_name == "T-Pose" or library.has_animation(clip_name):
				continue
			library.add_animation(
				clip_name, other_library.get_animation(clip_name))
		instance.free()
	for clip_name in LOOP_CLIPS:
		if library.has_animation(clip_name):
			library.get_animation(clip_name).loop_mode = Animation.LOOP_LINEAR


func _blend_space(points: Array) -> AnimationNodeBlendSpace1D:
	var space := AnimationNodeBlendSpace1D.new()
	space.min_space = 0.0
	space.max_space = RUN_SPEED
	space.sync = true
	for point in points:
		var node := AnimationNodeAnimation.new()
		node.animation = point[1]
		space.add_blend_point(node, point[0], -1, point[1])
	return space


func _clip_node(clip_name: String) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = clip_name
	return node


func _build_animation_tree() -> void:
	var machine := AnimationNodeStateMachine.new()
	machine.add_node("locomotion", _blend_space([
		[0.0, "Idle_A"], [WALK_SPEED, "Walking_A"], [RUN_SPEED, "Running_A"],
	]), Vector2(0, 0))
	machine.add_node("crouch", _blend_space([
		[0.0, "Idle_A"], [CROUCH_SPEED, "Crouching"],
	]), Vector2(0, 120))
	machine.add_node("backward", _clip_node("Walking_Backwards"), Vector2(0, 240))
	machine.add_node("strafe_left", _clip_node("Running_Strafe_Left"), Vector2(0, 360))
	machine.add_node("strafe_right", _clip_node("Running_Strafe_Right"), Vector2(0, 480))
	machine.add_node("jump", _clip_node("Jump_Idle"), Vector2(0, 600))
	var states := ["locomotion", "crouch", "backward",
		"strafe_left", "strafe_right", "jump"]
	for from_state in states:
		for to_state in states:
			if from_state == to_state:
				continue
			var transition := AnimationNodeStateMachineTransition.new()
			transition.xfade_time = 0.15
			transition.advance_mode = \
				AnimationNodeStateMachineTransition.ADVANCE_MODE_ENABLED
			machine.add_transition(from_state, to_state, transition)
	_tree = AnimationTree.new()
	_tree.tree_root = machine
	_visual.add_child(_tree)
	_tree.anim_player = _tree.get_path_to(_player)
	_tree.active = true
	_playback = _tree.get("parameters/playback")


## 進みたい方向（水平、長さは問わない）と目標速度（m/s）を渡す。
func set_move(direction: Vector3, speed: float) -> void:
	direction.y = 0.0
	_move_direction = direction.normalized() if direction.length() > 0.001 \
		else Vector3.ZERO
	_target_speed = speed if _move_direction != Vector3.ZERO else 0.0


func stop() -> void:
	set_move(Vector3.ZERO, 0.0)


func set_crouch(enabled: bool) -> void:
	_crouching = enabled
	var shape := _capsule.shape as CapsuleShape3D
	shape.height = 1.0 if enabled else 1.6
	_capsule.position.y = shape.height * 0.5


## 向きを固定する。後退と横移動の確認用。
func set_facing_fixed(enabled: bool, yaw: float = 0.0) -> void:
	_facing_fixed = enabled
	_fixed_yaw = yaw


func jump() -> void:
	if is_on_floor() and _action_queue.is_empty():
		velocity.y = sqrt(2.0 * GRAVITY * JUMP_HEIGHT)


## クリップ列を順に再生する。各要素は [クリップ名, 保持秒]。
## 保持秒はクリップ長に足す静止時間で、保持系クリップの展示に使う。
func play_sequence(sequence: Array, action_move := Vector3.ZERO) -> void:
	_action_queue = sequence.duplicate()
	_action_move = action_move
	_action_timer = 0.0
	stop()
	_tree.active = false
	_next_action()


func is_busy() -> bool:
	return not _action_queue.is_empty()


func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


## つま先骨のワールド位置。計測用。接地中は足裏の接触点に近い。
func foot_position(side: String) -> Vector3:
	var bone := _skeleton.find_bone("toes." + side)
	var pose := _skeleton.get_bone_global_pose(bone)
	return _skeleton.global_transform * pose.origin


func _next_action() -> void:
	if _action_queue.is_empty():
		_tree.active = true
		_playback.travel("locomotion")
		_mode = "locomotion"
		return
	var item: Array = _action_queue[0]
	var clip_name: String = item[0]
	var hold: float = item[1] if item.size() > 1 else 0.0
	_player.play(clip_name, 0.2)
	_action_timer = _player.get_animation(clip_name).length + hold


func _physics_process(delta: float) -> void:
	if not _action_queue.is_empty():
		_action_timer -= delta
		if _action_timer <= 0.0:
			_action_queue.pop_front()
			_next_action()
		velocity.x = _action_move.x
		velocity.z = _action_move.z
	else:
		_update_movement(delta)

	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	elif velocity.y < 0.0:
		velocity.y = -0.1
	move_and_slide()
	_update_animation()


func _update_movement(delta: float) -> void:
	var desired := _move_direction * _target_speed
	var rate := ACCELERATION if _target_speed > horizontal_speed() \
		else DECELERATION
	velocity.x = move_toward(velocity.x, desired.x, rate * delta)
	velocity.z = move_toward(velocity.z, desired.z, rate * delta)

	if _facing_fixed:
		rotation.y = _fixed_yaw
	elif _move_direction != Vector3.ZERO:
		# モデルは +Z を向いている。
		var target_yaw := atan2(_move_direction.x, _move_direction.z)
		var diff := wrapf(target_yaw - rotation.y, -PI, PI)
		rotation.y += clampf(diff, -TURN_RATE * delta, TURN_RATE * delta)


func _update_animation() -> void:
	if not _action_queue.is_empty():
		return
	var on_floor := is_on_floor()
	var mode := "locomotion"
	if not on_floor:
		mode = "jump"
	elif _crouching:
		mode = "crouch"
	elif _facing_fixed and _move_direction != Vector3.ZERO:
		var forward := Vector3(sin(rotation.y), 0.0, cos(rotation.y))
		var right := Vector3(forward.z, 0.0, -forward.x)
		var forward_dot := _move_direction.dot(forward)
		var right_dot := _move_direction.dot(right)
		if forward_dot < -0.7:
			mode = "backward"
		elif right_dot > 0.7:
			mode = "strafe_right"
		elif right_dot < -0.7:
			mode = "strafe_left"
	if mode != _mode:
		_mode = mode
		_playback.travel(mode)
	var speed := horizontal_speed()
	_tree.set("parameters/locomotion/blend_position", speed)
	_tree.set("parameters/crouch/blend_position", speed)
	if on_floor and not _was_on_floor and speed < WALK_SPEED:
		# 着地クリップを短く見せる。移動中はブレンドへ直接戻す。
		play_sequence([["Jump_Land", 0.0]])
	_was_on_floor = on_floor
