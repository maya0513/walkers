class_name Mesh2MotionCharacter
extends CharacterBody3D
## Mesh2Motionのマネキンとクリップで動くキャラクター。
##
## 制御は速度ブレンドを核にし、状態は移動（向き追従）／移動（向き固定）／
## 空中／単発動作の4つだけを持つ。入力とカメラは持たず、移動方向と
## 目標速度を受け取る。日常・拡張動作は単発動作として再生する。
##
## 速度の目安はクリップの自然速度推定（reports/metrics.md）に合わせる。
## 歩行0.98m/s、走行2.74m/s、後退1.02m/s、横移動0.8m/s。

signal single_finished(clip_name: String)

const WALK_SPEED := 0.98
const RUN_SPEED := 2.74
const BACK_SPEED := 1.02
const STRAFE_SPEED := 0.8
const ACCELERATION := 8.0
const DECELERATION := 10.0
const TURN_RATE := 10.0
const JUMP_VELOCITY := 4.5
const GRAVITY := 9.8

var move_direction := Vector3.ZERO  # ワールド座標、水平成分のみ使う
var target_speed := 0.0
var heading_fixed := false
var fixed_facing := Vector3(0, 0, -1)

var _playback: AnimationNodeStateMachinePlayback
var _single_node: AnimationNodeAnimation
var _single_timescale: AnimationNodeTimeScale
var _single_name := ""
var _skeleton: Skeleton3D
var _was_on_floor := true
var _jump_single := false


func _ready() -> void:
	_skeleton = $Visual/model/Armature/Skeleton3D
	_build_animation()
	_playback = $AnimationTree.get("parameters/playback")
	$AnimationTree.animation_finished.connect(_on_animation_finished)


func _clip_key(file: String) -> String:
	return file.trim_suffix(".glb").replace("-", "_")


func _build_animation() -> void:
	var metadata = JSON.parse_string(
		FileAccess.get_file_as_string("res://assets/metadata.json"))
	var library := AnimationLibrary.new()
	for clip in metadata["clips"]:
		var scene: PackedScene = load("res://assets/animations/" + clip["file"])
		var inst = scene.instantiate()
		var player: AnimationPlayer = inst.find_child("AnimationPlayer", true, false)
		var anim: Animation = player.get_animation(player.get_animation_list()[0]).duplicate()
		anim.loop_mode = Animation.LOOP_LINEAR if clip["loop"] else Animation.LOOP_NONE
		library.add_animation(_clip_key(clip["file"]), anim)
		inst.free()
	$AnimationPlayer.add_animation_library("", library)

	var loco := AnimationNodeBlendSpace1D.new()
	loco.blend_mode = AnimationNodeBlendSpace1D.BLEND_MODE_INTERPOLATED
	loco.sync = true
	loco.min_space = 0.0
	loco.max_space = RUN_SPEED
	loco.add_blend_point(_anim_node("idle_subtle"), 0.0, -1, "idle_subtle")
	loco.add_blend_point(_anim_node("walk_female"), WALK_SPEED, -1, "walk_female")
	loco.add_blend_point(_anim_node("run_female"), RUN_SPEED, -1, "run_female")

	var fixed := AnimationNodeBlendSpace2D.new()
	fixed.sync = true
	fixed.min_space = Vector2(-1, -1)
	fixed.max_space = Vector2(1, 1)
	fixed.add_blend_point(_anim_node("idle_subtle"), Vector2(0, 0), -1, "idle_subtle")
	fixed.add_blend_point(_anim_node("walk_female"), Vector2(0, 1), -1, "walk_female")
	fixed.add_blend_point(_anim_node("walk_backwards"), Vector2(0, -1), -1, "walk_backwards")
	fixed.add_blend_point(_anim_node("strafe_left"), Vector2(-1, 0), -1, "strafe_left")
	fixed.add_blend_point(_anim_node("strafe_right"), Vector2(1, 0), -1, "strafe_right")

	_single_node = _anim_node("idle_subtle")
	_single_timescale = AnimationNodeTimeScale.new()
	var single_tree := AnimationNodeBlendTree.new()
	single_tree.add_node("clip", _single_node)
	single_tree.add_node("timescale", _single_timescale)
	single_tree.connect_node("timescale", 0, "clip")
	single_tree.connect_node("output", 0, "timescale")

	var machine := AnimationNodeStateMachine.new()
	machine.add_node("locomotion", loco)
	machine.add_node("fixed", fixed)
	machine.add_node("air", _anim_node("freefall"))
	machine.add_node("single", single_tree)
	for pair in [["locomotion", "fixed"], ["fixed", "locomotion"],
			["locomotion", "air"], ["fixed", "air"],
			["air", "locomotion"], ["air", "fixed"],
			["locomotion", "single"], ["fixed", "single"],
			["single", "locomotion"], ["single", "fixed"]]:
		var transition := AnimationNodeStateMachineTransition.new()
		transition.xfade_time = 0.2
		machine.add_transition(pair[0], pair[1], transition)
	$AnimationTree.tree_root = machine
	$AnimationTree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	$AnimationTree.active = true


func _anim_node(clip_name: String) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = clip_name
	return node


func play_single(clip_name: String, time_scale := 1.0) -> void:
	_single_name = clip_name
	_single_node.animation = clip_name
	$AnimationTree.set("parameters/single/timescale/scale", time_scale)
	_playback.travel("single")


func stop_single() -> void:
	_single_name = ""
	_playback.travel("fixed" if heading_fixed else "locomotion")


func is_single_playing() -> bool:
	return _single_name != "" and _playback.get_current_node() == "single"


func jump() -> void:
	if not is_on_floor():
		return
	velocity.y = JUMP_VELOCITY
	_jump_single = true
	var anim: Animation = $AnimationPlayer.get_animation("jump_2")
	var air_time := 2.0 * JUMP_VELOCITY / GRAVITY
	play_single("jump_2", anim.length / air_time)


func foot_world_positions() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for bone_name in ["foot_l", "foot_r"]:
		var pose := _skeleton.get_bone_global_pose(_skeleton.find_bone(bone_name))
		out.append(_skeleton.global_transform * pose.origin)
	return out


func _physics_process(delta: float) -> void:
	var on_floor := is_on_floor()
	if not on_floor:
		velocity.y -= GRAVITY * delta
	elif velocity.y < 0.0:
		velocity.y = -0.5

	var desired := Vector3.ZERO
	if move_direction.length() > 0.01 and not is_single_playing():
		desired = move_direction.normalized() * target_speed
	var horizontal := Vector3(velocity.x, 0, velocity.z)
	var rate := ACCELERATION if desired.length() > horizontal.length() else DECELERATION
	horizontal = horizontal.move_toward(desired, rate * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	var facing := fixed_facing if heading_fixed else horizontal
	if facing.length() > 0.1:
		var target_yaw := atan2(facing.x, facing.z)
		$Visual.rotation.y = lerp_angle($Visual.rotation.y, target_yaw,
				minf(1.0, TURN_RATE * delta))

	move_and_slide()

	# 状態の切り替え。単発動作中は着地でだけ移動へ戻る。
	if is_single_playing():
		if _jump_single and is_on_floor() and not _was_on_floor:
			_jump_single = false
			stop_single()
	elif not is_on_floor():
		if _playback.get_current_node() != "air":
			_playback.travel("air")
	else:
		var want := "fixed" if heading_fixed else "locomotion"
		if _playback.get_current_node() != want:
			_playback.travel(want)
	_was_on_floor = is_on_floor()

	var speed := Vector3(velocity.x, 0, velocity.z).length()
	$AnimationTree.set("parameters/locomotion/blend_position", speed)
	# 向き固定モードでは、キャラクター局所座標の速度で2軸ブレンドする。
	var local: Vector3 = $Visual.global_transform.basis.inverse() * Vector3(velocity.x, 0, velocity.z)
	$AnimationTree.set("parameters/fixed/blend_position",
			Vector2(local.x / STRAFE_SPEED, local.z / WALK_SPEED))


func _on_animation_finished(anim_name: StringName) -> void:
	if String(anim_name) == _single_name and not _jump_single:
		var finished := _single_name
		_single_name = ""
		_playback.travel("fixed" if heading_fixed else "locomotion")
		single_finished.emit(finished)
