class_name Mesh2MotionCharacter
extends CharacterBody3D
## Mesh2Motionのマネキンとクリップで動くキャラクター。
##
## 制御は速度ブレンドを核にし、移動（向き追従）／移動（向き固定）／
## 空中／単発動作に加え、日常動作の姿勢状態（しゃがみ、運搬、押す、
## 着座）を持つ。入力とカメラは持たず、移動方向と目標速度を受け取り、
## 姿勢の切り替えはデモ側が指示する。その他の日常・拡張動作は
## 単発動作として再生する。
##
## 速度の目安はクリップの自然速度推定（reports/metrics.md）に合わせる。
## 歩行0.98m/s、走行2.74m/s、後退1.02m/s、横移動0.8m/s、
## しゃがみ移動0.56m/s、運搬歩行0.63m/s、押す0.20m/s。
##
## 足IKは切り替え式で、接地した足の高さ（POSITION）と足裏角度（FULL）を
## 地面へ合わせる。水平位置は変えない。詳細はfoot_ik_modifier.gd。
##
## 方向転換も切り替え式で試す。OFFは向き補間のみ、PHASEは回転速度を
## 歩行周期（遊脚の有無）で変調、DECOUPLEは体の向きの追従を遅らせて
## 横・後ろ歩きクリップでつなぐ、LOCKは接地足を部分的にワールド固定、
## STEPは低速・大角度で手続き的に踏み替える、COMBINEDはその組み合わせ。

signal single_finished(clip_name: String)
signal carry_changed(carrying: bool)

enum FootIKMode { OFF, POSITION, FULL }
enum TurnMode { OFF, PHASE, DECOUPLE, LOCK, STEP, COMBINED }
enum Posture { STAND, CROUCH, CARRY, PUSH, SEATED }

const FootIKModifierScript := preload("res://character/foot_ik_modifier.gd")

const WALK_SPEED := 0.98
const RUN_SPEED := 2.74
const BACK_SPEED := 1.02
const STRAFE_SPEED := 0.8
const CROUCH_SPEED := 0.56
const CARRY_SPEED := 0.63
const PUSH_SPEED := 0.20
const ACCELERATION := 8.0
const DECELERATION := 10.0
const TURN_RATE := 10.0
const JUMP_VELOCITY := 4.5
const GRAVITY := 9.8

var move_direction := Vector3.ZERO  # ワールド座標、水平成分のみ使う
var target_speed := 0.0
var heading_fixed := false
var fixed_facing := Vector3(0, 0, -1)
var foot_ik_mode := FootIKMode.FULL
# 階段で足IKの地面を斜面状の当たり判定（false）ではなく踏面形状
# （true、レイ専用レイヤー）から取るか。衝突判定は変わらない。
var stair_tread_ik := true
var turn_mode := TurnMode.COMBINED
var posture := Posture.STAND
var seated_talking := false
var _transition := ""  # sit_enter / sit_exit / pickup / drop
var _anchor_pos := Vector3.ZERO
var _anchor_yaw := 0.0
var _carry_box: MeshInstance3D
var _collision: CollisionShape3D
# 転換の状態。foot_ik_modifier.gdがLOCKとSTEPで読む。
var _yaw_error := 0.0  # 目標の向きと体の向きの差（rad）
var _step_targets: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _step_weights := [0.0, 0.0]
var _step_yaw := 0.0

var _playback: AnimationNodeStateMachinePlayback
var _single_node: AnimationNodeAnimation
var _single_timescale: AnimationNodeTimeScale
var _carry_node: AnimationNodeAnimation
var _carry_timescale: AnimationNodeTimeScale
var _push_node: AnimationNodeAnimation
var _push_timescale: AnimationNodeTimeScale
var _single_name := ""
var _single_done := false
var _skeleton: Skeleton3D
# IK適用後の最終姿勢。foot_ik_modifier.gdが毎フレーム記録する。
var _final_feet: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _final_balls: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _final_sole_normals: Array[Vector3] = [Vector3.UP, Vector3.UP]
var _final_valid := false
var _was_on_floor := true
var _jump_single := false
var _decouple_active := false
# STEP（踏み替え）の状態
var _step_active := false
var _step_foot := 0
var _step_t := 0.0
var _step_from := Vector3.ZERO
var _step_to := Vector3.ZERO
var _step_done := [false, false]


func _ready() -> void:
	_skeleton = $Visual/model/Armature/Skeleton3D
	_collision = $Collision
	_collision.shape = _collision.shape.duplicate()
	_build_animation()
	_build_foot_ik()
	# 運搬中の箱。手の間隔に合わせた寸法で胸の前に固定する。
	# 手ごとの位置合わせはしない。
	_carry_box = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.42, 0.32, 0.28)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.65, 0.5, 0.35)
	box.material = mat
	_carry_box.mesh = box
	_carry_box.position = Vector3(0, 1.02, 0.30)
	_carry_box.visible = false
	$Visual.add_child(_carry_box)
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

	var crouch := AnimationNodeBlendSpace1D.new()
	crouch.blend_mode = AnimationNodeBlendSpace1D.BLEND_MODE_INTERPOLATED
	crouch.sync = true
	crouch.min_space = 0.0
	crouch.max_space = CROUCH_SPEED
	crouch.add_blend_point(_anim_node("crouch_idle"), 0.0, -1, "crouch_idle")
	crouch.add_blend_point(_anim_node("crouch_walk"), CROUCH_SPEED, -1,
			"crouch_walk")

	_carry_node = _anim_node("walk_carry")
	_carry_timescale = AnimationNodeTimeScale.new()
	var carry_tree := AnimationNodeBlendTree.new()
	carry_tree.add_node("clip", _carry_node)
	carry_tree.add_node("timescale", _carry_timescale)
	carry_tree.connect_node("timescale", 0, "clip")
	carry_tree.connect_node("output", 0, "timescale")

	_push_node = _anim_node("push")
	_push_timescale = AnimationNodeTimeScale.new()
	var push_tree := AnimationNodeBlendTree.new()
	push_tree.add_node("clip", _push_node)
	push_tree.add_node("timescale", _push_timescale)
	push_tree.connect_node("timescale", 0, "clip")
	push_tree.connect_node("output", 0, "timescale")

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
	machine.add_node("crouch", crouch)
	machine.add_node("carry", carry_tree)
	machine.add_node("push", push_tree)
	machine.add_node("air", _anim_node("freefall"))
	machine.add_node("single", single_tree)
	for pair in [["locomotion", "fixed"], ["fixed", "locomotion"],
			["locomotion", "air"], ["fixed", "air"],
			["air", "locomotion"], ["air", "fixed"],
			["locomotion", "single"], ["fixed", "single"],
			["single", "locomotion"], ["single", "fixed"],
			["locomotion", "crouch"], ["crouch", "locomotion"],
			["fixed", "crouch"], ["crouch", "fixed"],
			["locomotion", "carry"], ["carry", "locomotion"],
			["fixed", "carry"], ["carry", "fixed"],
			["single", "carry"], ["carry", "single"],
			["locomotion", "push"], ["push", "locomotion"],
			["fixed", "push"], ["push", "fixed"]]:
		var transition := AnimationNodeStateMachineTransition.new()
		transition.xfade_time = 0.2
		machine.add_transition(pair[0], pair[1], transition)
	$AnimationTree.tree_root = machine
	$AnimationTree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	$AnimationTree.active = true


# 足IKのノード群を組み立てる。モディファイアは子順に実行されるため、
# 計測（PROBE）→左右のTwoBoneIK3D→左右の角度合わせ（ALIGN）の順に置く。
func _build_foot_ik() -> void:
	_skeleton.modifier_callback_mode_process = \
			Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
	var holder := Node3D.new()
	holder.name = "FootIK"
	add_child(holder)
	var targets: Array = []
	var poles: Array = []
	for side in ["Left", "Right"]:
		var target := Node3D.new()
		target.name = "Target" + side
		holder.add_child(target)
		targets.append(target)
		var pole := Node3D.new()
		pole.name = "Pole" + side
		holder.add_child(pole)
		poles.append(pole)
	var probe = FootIKModifierScript.new()
	probe.name = "FootIKProbe"
	probe.role = FootIKModifierScript.Role.PROBE
	probe.character = self
	probe.targets = targets
	probe.poles = poles
	_skeleton.add_child(probe)
	for i in 2:
		var suffix := "l" if i == 0 else "r"
		var ik := TwoBoneIK3D.new()
		ik.name = "FootIK" + ("Left" if i == 0 else "Right")
		ik.setting_count = 1
		ik.set_root_bone_name(0, "thigh_" + suffix)
		ik.set_middle_bone_name(0, "calf_" + suffix)
		ik.set_end_bone_name(0, "foot_" + suffix)
		ik.influence = 0.0
		_skeleton.add_child(ik)
		ik.set_target_node(0, ik.get_path_to(targets[i]))
		ik.set_pole_node(0, ik.get_path_to(poles[i]))
		probe.ik_nodes.append(ik)
		probe.foot_bones.append(_skeleton.find_bone("foot_" + suffix))
		probe.ball_bones.append(_skeleton.find_bone("ball_" + suffix))
	for i in 2:
		var suffix := "l" if i == 0 else "r"
		var align = FootIKModifierScript.new()
		align.name = "FootAlign" + ("Left" if i == 0 else "Right")
		align.role = FootIKModifierScript.Role.ALIGN
		align.character = self
		align.align_bone = _skeleton.find_bone("foot_" + suffix)
		align.align_index = i
		align.ball_bone = _skeleton.find_bone("ball_" + suffix)
		align.influence = 0.0
		_skeleton.add_child(align)
		probe.align_nodes.append(align)


func _anim_node(clip_name: String) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = clip_name
	return node


func play_single(clip_name: String, time_scale := 1.0) -> void:
	# ギャラリー再生は通常姿勢のときだけ。姿勢状態や遷移中は受け付けない。
	if posture != Posture.STAND or _transition != "":
		return
	_play_single(clip_name, time_scale)


func _play_single(clip_name: String, time_scale := 1.0) -> void:
	_single_name = clip_name
	_single_done = false
	_single_node.animation = clip_name
	$AnimationTree.set("parameters/single/timescale/scale", time_scale)
	_playback.travel("single")


func stop_single() -> void:
	_single_name = ""
	_playback.travel("fixed" if heading_fixed else "locomotion")


func is_single_playing() -> bool:
	return _single_name != "" and _playback.get_current_node() == "single"


func jump() -> void:
	if not is_on_floor() or posture != Posture.STAND or _transition != "":
		return
	velocity.y = JUMP_VELOCITY
	_jump_single = true
	var anim: Animation = $AnimationPlayer.get_animation("jump_2")
	var air_time := 2.0 * JUMP_VELOCITY / GRAVITY
	_play_single("jump_2", anim.length / air_time)


# --- 日常動作の姿勢状態 ---

func is_busy() -> bool:
	return _transition != "" or is_single_playing()


func foot_ik_active() -> bool:
	# 着座・押す・遷移中は足IKを切る。腰と座面、手と対象物の関係を優先する。
	return not is_single_playing() and _transition == "" \
			and posture in [Posture.STAND, Posture.CROUCH, Posture.CARRY]


func set_facing(dir: Vector3) -> void:
	if dir.length() > 0.01:
		$Visual.rotation.y = atan2(dir.x, dir.z)


func facing_dir() -> Vector3:
	var f: Vector3 = $Visual.global_transform.basis.z
	f.y = 0.0
	return f.normalized()


func set_crouch(enabled: bool) -> bool:
	if _transition != "" or not is_on_floor():
		return false
	if enabled and posture == Posture.STAND:
		posture = Posture.CROUCH
		_set_capsule(1.1)
		return true
	if not enabled and posture == Posture.CROUCH:
		posture = Posture.STAND
		_set_capsule(1.7)
		return true
	return false


func _set_capsule(height: float) -> void:
	var capsule := _collision.shape as CapsuleShape3D
	capsule.height = height
	_collision.position.y = height * 0.5


func start_carry() -> bool:
	if posture != Posture.STAND or _transition != "" or not is_on_floor():
		return false
	_transition = "pickup"
	_play_single("pickup_table")
	return true


func drop_carry() -> bool:
	if posture != Posture.CARRY or _transition != "":
		return false
	_transition = "drop"
	_play_single("pickup_table")
	return true


func start_push() -> bool:
	if posture != Posture.STAND or _transition != "" or not is_on_floor():
		return false
	posture = Posture.PUSH
	fixed_facing = facing_dir()
	return true


func stop_push() -> bool:
	if posture != Posture.PUSH:
		return false
	posture = Posture.STAND
	return true


# anchor_pos は椅子の前で立つ位置（足の原点）、anchor_yaw は座ったときの
# 体の向き。クリップ側で骨盤が後方へ下がるため、座面は anchor から
# 向きと反対へ約0.33mの位置に来る前提で椅子を置く。
func sit_down(anchor_pos: Vector3, anchor_yaw: float) -> bool:
	if posture != Posture.STAND or _transition != "" or not is_on_floor():
		return false
	_transition = "sit_enter"
	_anchor_pos = anchor_pos
	_anchor_yaw = anchor_yaw
	_play_single("sitting_enter")
	return true


func stand_up() -> bool:
	if posture != Posture.SEATED or _transition != "":
		return false
	_transition = "sit_exit"
	_play_single("sitting_exit")
	return true


func set_seated_talking(talking: bool) -> void:
	seated_talking = talking
	if posture == Posture.SEATED and _transition == "":
		_single_name = "sitting_talking" if talking else "sitting_idle"
		_single_node.animation = _single_name


func foot_world_positions() -> Array[Vector3]:
	if _final_valid:
		return _final_feet.duplicate()
	return _bone_world_positions(["foot_l", "foot_r"])


func ball_world_positions() -> Array[Vector3]:
	if _final_valid:
		return _final_balls.duplicate()
	return _bone_world_positions(["ball_l", "ball_r"])


# 足裏法線の近似。ball骨のZ軸が静止姿勢でほぼ真上を向く。
func sole_world_normals() -> Array[Vector3]:
	if _final_valid:
		return _final_sole_normals.duplicate()
	var out: Array[Vector3] = []
	for bone_name in ["ball_l", "ball_r"]:
		var pose := _skeleton.get_bone_global_pose(_skeleton.find_bone(bone_name))
		out.append((_skeleton.global_transform.basis * pose.basis.z).normalized())
	return out


func _bone_world_positions(bone_names: Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for bone_name in bone_names:
		var pose := _skeleton.get_bone_global_pose(_skeleton.find_bone(bone_name))
		out.append(_skeleton.global_transform * pose.origin)
	return out


# 転換モードごとの向き追従の速さ（指数補間の係数）。
func _turn_rate(speed: float) -> float:
	match turn_mode:
		TurnMode.PHASE, TurnMode.COMBINED:
			if _step_active:
				return 3.5
			# 遊脚がある間（左右の足の高さ差が大きい間）に回転を寄せ、
			# 両足接地の間は緩める。空中では速く回してよい。
			if not is_on_floor():
				return 14.0
			var swing := 0.0
			if _final_valid:
				swing = clampf(absf(_final_feet[0].y - _final_feet[1].y) \
						/ 0.10, 0.0, 1.0)
			var base := lerpf(3.5, 14.0, swing)
			# COMBINEDでは向き分離とロックが効くため全体を少し緩める。
			return base * 0.7 if turn_mode == TurnMode.COMBINED else base
		TurnMode.DECOUPLE:
			# 歩行速度域では追従を遅らせ、横・後ろ歩きでつなぐ。
			# 走行では素材が合わないため従来の速さに戻す。
			return 4.0 if speed < 1.4 else TURN_RATE
		TurnMode.LOCK:
			return 6.0
		TurnMode.STEP:
			return 3.5 if _step_active else TURN_RATE
		_:
			return TURN_RATE


# STEP: 低速で向きの差が大きいとき、足を1つずつ目標の向きの立ち位置へ
# 踏み替える。目標はfoot_ik_modifier.gdがIK目標として使う。
func _update_step(delta: float, target_yaw: float, speed: float) -> void:
	if turn_mode not in [TurnMode.STEP, TurnMode.COMBINED] \
			or not is_on_floor() or is_single_playing() or not _final_valid:
		_step_active = false
		_step_weights = [0.0, 0.0]
		return
	if not _step_active:
		# 移動意図があるときは発動しない。180度転換で速度が0を
		# 横切る瞬間に踏み替えが割り込むのを防ぐ。
		if speed > 0.35 or target_speed > 0.35 \
				or absf(_yaw_error) < deg_to_rad(35.0):
			_step_weights = [0.0, 0.0]
			return
		_step_active = true
		_step_done = [false, false]
		_step_yaw = target_yaw
		# 目標の立ち位置から遠い方の足から踏み替える。
		var d0 := _final_feet[0].distance_to(_stance_pos(0, target_yaw))
		var d1 := _final_feet[1].distance_to(_stance_pos(1, target_yaw))
		_begin_step(0 if d0 >= d1 else 1, target_yaw)
		return
	_step_t += delta / 0.3
	var t := clampf(_step_t, 0.0, 1.0)
	var smooth := t * t * (3.0 - 2.0 * t)
	var pos := _step_from.lerp(_step_to, smooth)
	pos.y += sin(t * PI) * 0.07
	_step_targets[_step_foot] = pos
	_step_weights[_step_foot] = 0.95
	_step_weights[1 - _step_foot] = 0.0
	if _step_t >= 1.0:
		_step_done[_step_foot] = true
		if _step_done[0] and _step_done[1]:
			_step_active = false
			_step_weights = [0.0, 0.0]
		else:
			_begin_step(1 - _step_foot, target_yaw)


func _begin_step(foot: int, target_yaw: float) -> void:
	_step_foot = foot
	_step_t = 0.0
	_step_from = _final_feet[foot]
	_step_to = _stance_pos(foot, target_yaw)
	_step_targets[foot] = _step_from


func _stance_pos(foot: int, yaw: float) -> Vector3:
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var side := -0.11 if foot == 0 else 0.11
	return global_position + right * side + Vector3(0.0, 0.098, 0.0)


func _physics_process(delta: float) -> void:
	var on_floor := is_on_floor()
	if not on_floor:
		velocity.y -= GRAVITY * delta
	elif velocity.y < 0.0:
		velocity.y = -0.5

	var desired := Vector3.ZERO
	if move_direction.length() > 0.01 and not is_single_playing() \
			and _transition == "":
		var cap := target_speed
		match posture:
			Posture.CROUCH:
				cap = minf(cap, CROUCH_SPEED)
			Posture.CARRY:
				cap = minf(cap, CARRY_SPEED)
			Posture.PUSH:
				cap = minf(cap, PUSH_SPEED)
			Posture.SEATED:
				cap = 0.0
		desired = move_direction.normalized() * cap
		if posture == Posture.PUSH:
			# 押す間は対象の方向への前進だけ。横・後退入力は進まない。
			var forward := facing_dir()
			desired = forward * maxf(0.0, desired.dot(forward))
	var horizontal := Vector3(velocity.x, 0, velocity.z)
	var rate := ACCELERATION if desired.length() > horizontal.length() else DECELERATION
	horizontal = horizontal.move_toward(desired, rate * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z

	# 着座の遷移中はアンカーへ位置と向きを寄せる。
	if _transition in ["sit_enter", "sit_exit"]:
		var anchor := Vector3(_anchor_pos.x, global_position.y, _anchor_pos.z)
		global_position = global_position.lerp(anchor,
				minf(1.0, 6.0 * delta))
		$Visual.rotation.y = lerp_angle($Visual.rotation.y, _anchor_yaw,
				minf(1.0, 6.0 * delta))
	var facing := fixed_facing if heading_fixed \
			or posture in [Posture.PUSH, Posture.SEATED] else horizontal
	if _transition in ["sit_enter", "sit_exit"]:
		facing = Vector3.ZERO
	if facing.length() > 0.1:
		var target_yaw := atan2(facing.x, facing.z)
		_yaw_error = angle_difference($Visual.rotation.y, target_yaw)
		_update_step(delta, target_yaw, horizontal.length())
		var turn_rate := _turn_rate(horizontal.length())
		if posture in [Posture.CROUCH, Posture.CARRY]:
			turn_rate *= 0.6
		$Visual.rotation.y = lerp_angle($Visual.rotation.y, target_yaw,
				minf(1.0, turn_rate * delta))
	else:
		_yaw_error = 0.0
		_step_active = false
		_step_weights = [0.0, 0.0]
	_decouple_active = turn_mode in [TurnMode.DECOUPLE, TurnMode.COMBINED] \
			and posture == Posture.STAND \
			and not heading_fixed and is_on_floor() \
			and absf(_yaw_error) > deg_to_rad(20.0) \
			and horizontal.length() > 0.2 and horizontal.length() < 1.4

	move_and_slide()

	# AnimationTreeのanimation_finishedは状態機械経由では届かないため、
	# 単発クリップの終了は再生位置で検出する。ループクリップは位置が
	# 巻き戻るためここには来ない。
	if _single_name != "" and not _single_done and not _jump_single \
			and _playback.get_current_node() == "single":
		var length := _playback.get_current_length()
		if length > 0.0 and _playback.get_current_play_position() \
				>= length - 0.001:
			_single_done = true
			_on_animation_finished(StringName(_single_name))

	# 状態の切り替え。単発動作中は着地でだけ移動へ戻る。
	if _jump_single and is_on_floor() and not _was_on_floor:
		_jump_single = false
		if is_single_playing():
			stop_single()
	elif is_single_playing() or _transition != "":
		# 単発・遷移クリップの再生中は状態機械を上書きしない。
		# 遷移のクロスフェード中は現在のノードがまだ単発になっていない。
		pass
	elif not is_on_floor():
		if _playback.get_current_node() != "air":
			_playback.travel("air")
	else:
		var want := "fixed" if heading_fixed or _decouple_active else "locomotion"
		match posture:
			Posture.CROUCH:
				want = "crouch"
			Posture.CARRY:
				want = "carry"
			Posture.PUSH:
				want = "push"
		if _playback.get_current_node() != want:
			_playback.travel(want)
	_was_on_floor = is_on_floor()

	var speed := Vector3(velocity.x, 0, velocity.z).length()
	$AnimationTree.set("parameters/locomotion/blend_position", speed)
	$AnimationTree.set("parameters/crouch/blend_position", speed)
	# 運搬と押すは静止用クリップがないため、速度比で再生速度を落とし、
	# 停止時はその姿勢で止める。
	$AnimationTree.set("parameters/carry/timescale/scale",
			clampf(speed / CARRY_SPEED, 0.0, 1.2))
	$AnimationTree.set("parameters/push/timescale/scale",
			clampf(speed / PUSH_SPEED, 0.0, 1.2))
	# 向き固定モードでは、キャラクター局所座標の速度で2軸ブレンドする。
	var local: Vector3 = $Visual.global_transform.basis.inverse() * Vector3(velocity.x, 0, velocity.z)
	$AnimationTree.set("parameters/fixed/blend_position",
			Vector2(local.x / STRAFE_SPEED, local.z / WALK_SPEED))


func _on_animation_finished(anim_name: StringName) -> void:
	if String(anim_name) != _single_name or _jump_single:
		return
	var finished := _single_name
	match _transition:
		"pickup":
			_transition = ""
			posture = Posture.CARRY
			_carry_box.visible = true
			_single_name = ""
			_playback.travel("carry")
			carry_changed.emit(true)
		"drop":
			_transition = ""
			posture = Posture.STAND
			_carry_box.visible = false
			_single_name = ""
			_playback.travel("fixed" if heading_fixed else "locomotion")
			carry_changed.emit(false)
		"sit_enter":
			_transition = ""
			posture = Posture.SEATED
			global_position = Vector3(_anchor_pos.x, global_position.y,
					_anchor_pos.z)
			$Visual.rotation.y = _anchor_yaw
			_single_name = "sitting_talking" if seated_talking \
					else "sitting_idle"
			_single_done = true
			_single_node.animation = _single_name
			_playback.travel("single")
		"sit_exit":
			_transition = ""
			posture = Posture.STAND
			_single_name = ""
			_playback.travel("fixed" if heading_fixed else "locomotion")
		_:
			_single_name = ""
			_playback.travel("fixed" if heading_fixed else "locomotion")
			single_finished.emit(finished)
