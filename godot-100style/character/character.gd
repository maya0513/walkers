class_name HumanoidCharacter
extends CharacterBody3D
## 速度駆動の人型キャラクター。
## 入力方向と目標速度を外から受け取り、加速・減速・向き・重力と
## Idle / Walk / Jog の速度ブレンドだけを行う。カメラと入力は持たない。

const WALK_SPEED := 0.912 # Walkクリップの自然速度 (m/s)
const JOG_SPEED := 1.779 # Jogクリップの自然速度 (m/s)
const ACCELERATION := 3.0 # m/s^2
const DECELERATION := 4.0 # m/s^2
const AIR_ACCELERATION := 1.0 # m/s^2
const TURN_RATE_SLOW := deg_to_rad(540.0) # rad/s、低速時
const TURN_RATE_FAST := deg_to_rad(300.0) # rad/s、走行時
const MAX_FALL_SPEED := 20.0 # m/s

## ワールド座標での移動方向（XZ、長さ0で静止）。demo側が毎フレーム書く。
var input_direction := Vector3.ZERO
## 目標速度 (m/s)。0、WALK_SPEED、JOG_SPEEDのいずれかを想定する。
var target_speed := 0.0

var _tree: AnimationTree
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func _ready() -> void:
	floor_snap_length = 0.3
	floor_max_angle = deg_to_rad(45.0)
	safe_margin = 0.01
	_build_animation_tree()


func _physics_process(delta: float) -> void:
	var direction := input_direction
	direction.y = 0.0
	if direction.length() > 1.0:
		direction = direction.normalized()

	var horizontal := Vector3(velocity.x, 0.0, velocity.z)
	var goal := direction * target_speed
	var rate := ACCELERATION
	if not is_on_floor():
		rate = AIR_ACCELERATION
	elif goal.length() < horizontal.length():
		rate = DECELERATION
	horizontal = horizontal.move_toward(goal, rate * delta)

	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if is_on_floor():
		velocity.y = -0.1
	else:
		velocity.y = maxf(velocity.y - _gravity * delta, -MAX_FALL_SPEED)
	move_and_slide()

	if direction.length() > 0.01:
		_turn_toward(direction, delta)
	_update_blend()


## 水平速度 (m/s)。計測と表示用。
func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


func _turn_toward(direction: Vector3, delta: float) -> void:
	# モデルは+Zを向いている。
	var goal_yaw := atan2(direction.x, direction.z)
	var t := clampf(horizontal_speed() / JOG_SPEED, 0.0, 1.0)
	var rate := lerpf(TURN_RATE_SLOW, TURN_RATE_FAST, t)
	var diff := angle_difference(rotation.y, goal_yaw)
	rotation.y += clampf(diff, -rate * delta, rate * delta)


func _update_blend() -> void:
	var speed := horizontal_speed()
	_tree.set("parameters/blend/blend_amount", clampf(speed / WALK_SPEED, 0.0, 1.0))
	_tree.set("parameters/move/blend_position", clampf(speed, WALK_SPEED, JOG_SPEED))


func _build_animation_tree() -> void:
	var model: Node3D = $Visual/gray_humanoid
	var player: AnimationPlayer = model.get_node("AnimationPlayer")
	for clip in ["Idle", "Walk", "Jog"]:
		player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR

	var idle := AnimationNodeAnimation.new()
	idle.animation = "Idle"
	var walk := AnimationNodeAnimation.new()
	walk.animation = "Walk"
	var jog := AnimationNodeAnimation.new()
	jog.animation = "Jog"

	var move := AnimationNodeBlendSpace1D.new()
	move.min_space = WALK_SPEED
	move.max_space = JOG_SPEED
	move.sync = true
	move.add_blend_point(walk, WALK_SPEED, -1, "Walk")
	move.add_blend_point(jog, JOG_SPEED, -1, "Jog")

	var blend := AnimationNodeBlend2.new()
	blend.sync = true

	var root := AnimationNodeBlendTree.new()
	root.add_node("idle", idle, Vector2(-320, 0))
	root.add_node("move", move, Vector2(-320, 160))
	root.add_node("blend", blend, Vector2(-80, 80))
	root.connect_node("blend", 0, "idle")
	root.connect_node("blend", 1, "move")
	root.connect_node("output", 0, "blend")

	_tree = AnimationTree.new()
	_tree.tree_root = root
	add_child(_tree)
	_tree.root_node = NodePath("../Visual/gray_humanoid")
	_tree.anim_player = NodePath("../Visual/gray_humanoid/AnimationPlayer")
	# Root骨の水平移動は抽出して捨てる。Hipsの上下動は残る。
	_tree.root_motion_track = NodePath("Humanoid/Skeleton3D:Root")
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	_tree.active = true
	_update_blend()
