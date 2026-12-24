extends Node3D
## 反応レイヤーの最小試行。衝撃に対するよろけ・転倒・起き上がりを扱う。
##
## 案A（ANIM）はよろけ・転倒・起き上がりまでアニメーション主導、
## 案B（RAGDOLL）はよろけまでは案Aと共通で、転倒が確定した時点から
## 通常ラグドール（PhysicalBoneSimulator3D）に切り替え、静止後に
## 案Aと同じ起き上がりクリップへ接続する。衝撃は質量で正規化した
## 運動量変化（速度変化換算 m/s）で定義し、転倒判定の規則は
## 案A・案Bで共通に事前固定する。
##
## 既定は通常起動で有効、入力再生・代表カット・ギャラリー録画では
## 無効（二次モーションと同じ扱い。ベースライン計測を変えないため）。
## 無効時は物理ボーンをシミュレーションせず、衝撃も受け付けない。

const RecordScript := preload("res://character/reaction_record_modifier.gd")

enum Mode { ANIM, RAGDOLL }
enum State { IDLE, STAGGER, FALL, RAGDOLL, HOLD, GETUP }

# 体ごとの骨名プロファイル。役割名 -> [骨名, 半径m, 質量kg, 振れ角上限deg]
const PROFILES := {
	"mesh2motion": {
		"pelvis": ["pelvis", 0.15, 10.0, 0.0],
		"spine": ["spine_01", 0.13, 6.0, 35.0],
		"chest": ["spine_02", 0.14, 7.0, 35.0],
		"upper_chest": ["spine_03", 0.14, 7.0, 35.0],
		"neck": ["neck_01", 0.07, 2.0, 40.0],
		"head": ["head", 0.11, 5.0, 45.0],
		"upperarm_l": ["upperarm_l", 0.055, 2.5, 75.0],
		"lowerarm_l": ["lowerarm_l", 0.045, 2.0, 70.0],
		"hand_l": ["hand_l", 0.04, 1.0, 50.0],
		"upperarm_r": ["upperarm_r", 0.055, 2.5, 75.0],
		"lowerarm_r": ["lowerarm_r", 0.045, 2.0, 70.0],
		"hand_r": ["hand_r", 0.04, 1.0, 50.0],
		"thigh_l": ["thigh_l", 0.09, 7.0, 75.0],
		"calf_l": ["calf_l", 0.08, 4.0, 70.0],
		"foot_l": ["foot_l", 0.07, 1.5, 45.0],
		"thigh_r": ["thigh_r", 0.09, 7.0, 75.0],
		"calf_r": ["calf_r", 0.08, 4.0, 70.0],
		"foot_r": ["foot_r", 0.07, 1.5, 45.0],
	},
	"rocketbox": {
		"pelvis": ["Hips", 0.15, 10.0, 0.0],
		"spine": ["Spine", 0.13, 6.0, 35.0],
		"chest": ["Chest", 0.14, 7.0, 35.0],
		"upper_chest": ["UpperChest", 0.14, 7.0, 35.0],
		"neck": ["Neck", 0.07, 2.0, 40.0],
		"head": ["Head", 0.11, 5.0, 45.0],
		"upperarm_l": ["LeftUpperArm", 0.055, 2.5, 75.0],
		"lowerarm_l": ["LeftLowerArm", 0.045, 2.0, 70.0],
		"hand_l": ["LeftHand", 0.04, 1.0, 50.0],
		"upperarm_r": ["RightUpperArm", 0.055, 2.5, 75.0],
		"lowerarm_r": ["RightLowerArm", 0.045, 2.0, 70.0],
		"hand_r": ["RightHand", 0.04, 1.0, 50.0],
		"thigh_l": ["LeftUpperLeg", 0.09, 7.0, 75.0],
		"calf_l": ["LeftLowerLeg", 0.08, 4.0, 70.0],
		"foot_l": ["LeftFoot", 0.07, 1.5, 45.0],
		"thigh_r": ["RightUpperLeg", 0.09, 7.0, 75.0],
		"calf_r": ["RightLowerLeg", 0.08, 4.0, 70.0],
		"foot_r": ["RightFoot", 0.07, 1.5, 45.0],
	},
}
const PROFILE_ALIASES := {"rocketbox-facial": "rocketbox", "mpfb": "mesh2motion"}

const STAGGER_TIME := 0.45
const STAGGER_WEAK_TIME := 0.7
const FALL_CLIP_TIME := 1.6
const HOLD_TIME := 0.5
const GETUP_CLIP_TIME := 1.5417
const RAGDOLL_MIN_TIME := 0.8
const RAGDOLL_MAX_TIME := 5.5
const SETTLE_TIME := 0.3
const INFLUENCE_FADE_TIME := 0.8
const FALL_THRESHOLD := 2.2

var enabled := false
var mode := Mode.RAGDOLL
var state := State.IDLE
var last_result := {}

var _character: CharacterBody3D
var _skeleton: Skeleton3D
var _simulator: PhysicalBoneSimulator3D
var _record: SkeletonModifier3D
var _physical := {}  # 役割名 -> PhysicalBone3D
var _total_mass := 0.0
var _t := 0.0
var _elapsed := 0.0
var _will_fall := false
var _push_dir := Vector3.ZERO
var _dv := 0.0
var _part := "chest"
var _settle_t := 0.0
var _settle_timeout := false
var _pose_class := ""
var _prev_pelvis := Vector3.ZERO
var _prev_valid := false
var _pelvis_jump_max := 0.0
var _pelvis_jump_t := 0.0
var _min_bone_y := INF
var _min_bone_name := ""
var _min_bone_state := ""
var _fallen := false
var _saved_gaze := true
var _saved_hand := true
var _clip_done := false
var _getup_root_start := Vector3.ZERO
var _getup_root_end := Vector3.ZERO
var _getup_yaw_start := 0.0
var _getup_yaw_end := 0.0


func setup(character: CharacterBody3D, skeleton: Skeleton3D,
		body_id: String) -> void:
	_character = character
	_skeleton = skeleton
	state = State.IDLE
	_physical.clear()
	_total_mass = 0.0
	var profile_id: String = PROFILE_ALIASES.get(body_id, body_id)
	var profile: Dictionary = PROFILES[profile_id]
	_simulator = PhysicalBoneSimulator3D.new()
	_simulator.name = "ReactionRagdoll"
	_simulator.influence = 0.0
	_simulator.active = false
	skeleton.add_child(_simulator)
	for role in profile:
		var spec: Array = profile[role]
		var bone := skeleton.find_bone(spec[0])
		if bone < 0:
			continue
		var length := 0.22
		for child in skeleton.get_bone_children(bone):
			length = maxf(length, skeleton.get_bone_rest(child).origin.length())
		var pb := PhysicalBone3D.new()
		pb.name = "PB_" + role
		pb.bone_name = spec[0]
		pb.mass = spec[2]
		pb.collision_layer = 4
		pb.collision_mask = 1
		pb.can_sleep = false
		pb.linear_damp = 0.2
		pb.angular_damp = 1.5
		if role == "pelvis":
			pb.joint_type = PhysicalBone3D.JOINT_TYPE_NONE
		else:
			pb.joint_type = PhysicalBone3D.JOINT_TYPE_CONE
			pb.set("joint_constraints/swing_span", spec[3])
			pb.set("joint_constraints/twist_span", 70.0)
		var shape_node := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = spec[1]
		capsule.height = length + spec[1] * 2.0
		shape_node.shape = capsule
		shape_node.position = Vector3(0, length * 0.5, 0)
		pb.add_child(shape_node)
		_simulator.add_child(pb)
		_physical[role] = pb
		_total_mass += spec[2]
	# 記録モディファイアはシミュレーターの後に置く。
	_record = RecordScript.new()
	_record.name = "ReactionRecord"
	_record.pelvis_bone = skeleton.find_bone(profile["pelvis"][0])
	_record.head_bone = skeleton.find_bone(profile["head"][0])
	for role in profile:
		var bone := skeleton.find_bone(profile[role][0])
		if bone >= 0:
			_record.role_bones.append(bone)
			_record.role_names.append(role)
	skeleton.add_child(_record)


func is_active() -> bool:
	return state != State.IDLE


func freeze_root() -> bool:
	return state in [State.RAGDOLL, State.GETUP] and mode == Mode.RAGDOLL


# 転倒判定の規則。案A・案B共通で事前に固定する。
# dvは速度変化換算の衝撃、dir_nameは当たった向き、partは部位。
static func will_fall(dv: float, dir_name: String, part: String,
		moving: bool) -> bool:
	var score := dv
	match dir_name:
		"front":
			score *= 0.9
		"back":
			score *= 1.1
		"left", "right":
			score *= 1.15
	match part:
		"pelvis":
			score *= 0.85
		"shoulder":
			score *= 1.1
	if moving:
		score *= 1.05
	return score >= FALL_THRESHOLD


func apply_impulse(push_dir: Vector3, dv: float, dir_name: String,
		part: String) -> bool:
	if not enabled or state != State.IDLE:
		return false
	if _character.posture != 0 or _character.is_busy():
		return false
	_push_dir = push_dir.normalized()
	_dv = dv
	_part = part
	var moving := Vector2(_character.velocity.x,
			_character.velocity.z).length() > 0.2
	_will_fall = will_fall(dv, dir_name, part, moving)
	state = State.STAGGER
	_t = 0.0
	_elapsed = 0.0
	_settle_t = 0.0
	_settle_timeout = false
	_pose_class = ""
	_pelvis_jump_max = 0.0
	_min_bone_y = INF
	_fallen = false
	_prev_valid = false
	_clip_done = false
	last_result = {}
	# よろけのルート移動。衝撃方向へ押し出され、減速して止まる。
	_character.velocity.x += _push_dir.x * dv * 0.55
	_character.velocity.z += _push_dir.z * dv * 0.55
	_character.play_reaction_clip("idle_hurt", 1.6)
	return true


func on_clip_finished(_clip_name: String) -> void:
	_clip_done = true


func physics_update(delta: float) -> void:
	if state == State.IDLE:
		return
	_t += delta
	_elapsed += delta
	if _record and _record.valid:
		if _prev_valid:
			var jump: float = _record.pelvis_world.distance_to(_prev_pelvis)
			# 跳ねは起き上がり接続時の遷移だけを測る。転倒中の
			# 骨盤移動と、ルート再配置直後の1フレームは除く。
			if state == State.GETUP and _t > 0.05 and jump > _pelvis_jump_max:
				_pelvis_jump_max = jump
				_pelvis_jump_t = _t
		_prev_pelvis = _record.pelvis_world
		_prev_valid = true
		if _record.min_bone_y < _min_bone_y:
			_min_bone_y = _record.min_bone_y
			_min_bone_name = _record.min_bone_name
			_min_bone_state = State.keys()[state]
		if _record.pelvis_world.y < 0.45:
			_fallen = true
	match state:
		State.STAGGER:
			var limit := STAGGER_TIME if _will_fall else STAGGER_WEAK_TIME
			if _t >= limit:
				if _will_fall:
					_start_fall()
				else:
					_recover()
		State.FALL:
			if _t >= FALL_CLIP_TIME:
				state = State.HOLD
				_t = 0.0
		State.HOLD:
			if _t >= HOLD_TIME:
				_start_getup_anim()
		State.RAGDOLL:
			if _record and _record.valid:
				_character.global_position.x = _record.pelvis_world.x
				_character.global_position.z = _record.pelvis_world.z
			if _t >= RAGDOLL_MIN_TIME and _is_settled():
				_settle_t += delta
			else:
				_settle_t = 0.0
			if _settle_t >= SETTLE_TIME:
				_start_getup_ragdoll()
			elif _t >= RAGDOLL_MAX_TIME:
				_settle_timeout = true
				_start_getup_ragdoll()
		State.GETUP:
			_character.global_position.y = 0.09 * clampf(
					1.0 - _t / GETUP_CLIP_TIME, 0.0, 1.0)
			if mode == Mode.RAGDOLL and _simulator:
				# アニメーションのクロスフェードが起き上がり開始姿勢へ
				# 寄るまで待ち、それから物理姿勢をフェードアウトする。
				var fade := clampf(
						maxf(_t - 0.2, 0.0) / INFLUENCE_FADE_TIME, 0.0, 1.0)
				var eased := fade * fade * (3.0 - 2.0 * fade)
				_simulator.influence = 1.0 - eased
				var root_pos := _getup_root_start.lerp(_getup_root_end, eased)
				_character.global_position.x = root_pos.x
				_character.global_position.z = root_pos.z
				if _t >= 0.2 + INFLUENCE_FADE_TIME \
						and _simulator.influence <= 0.0:
					_simulator.physical_bones_stop_simulation()
					_character.set_collision_enabled(true)
			if _t >= GETUP_CLIP_TIME:
				_recover()


func _start_fall() -> void:
	_t = 0.0
	_saved_gaze = _character.secondary.gaze_enabled
	_saved_hand = _character.secondary.hand_enabled
	_character.secondary.gaze_enabled = false
	_character.secondary.hand_enabled = false
	if mode == Mode.ANIM:
		state = State.FALL
		_character.velocity.x += _push_dir.x * _dv * 0.35
		_character.velocity.z += _push_dir.z * _dv * 0.35
		# death_a（4.5833秒）を1.6秒へ圧縮して転倒として使う。
		_character.play_reaction_clip("death_a", 4.5833 / FALL_CLIP_TIME)
		return
	state = State.RAGDOLL
	# ラグドールの下地姿勢を起き上がり開始姿勢にしておく。
	# 起き上がり接続で物理姿勢からアニメーション姿勢へ移る際の
	# 跳ねと床へのめり込みを減らすため。
	_character.play_reaction_clip("laytoidle", 0.01)
	var inherit := Vector3(_character.velocity.x, 0, _character.velocity.z)
	_character.velocity = Vector3.ZERO
	_character.set_collision_enabled(false)
	_simulator.active = true
	_simulator.influence = 1.0
	_simulator.physical_bones_start_simulation()
	for role in _physical:
		_physical[role].linear_velocity = inherit
	# 衝撃は部位と骨盤へ分けて与える。部位側を強くして回転を作る。
	var part_role := "upper_chest"
	match _part:
		"pelvis":
			part_role = "pelvis"
		"shoulder":
			part_role = "upperarm_l"
	if _physical.has(part_role):
		_physical[part_role].apply_central_impulse(
				_push_dir * _total_mass * _dv * 0.22
				+ Vector3.UP * _total_mass * 0.15)
	if _physical.has("pelvis") and part_role != "pelvis":
		_physical["pelvis"].apply_central_impulse(
				_push_dir * _total_mass * _dv * 0.15)


func _is_settled() -> bool:
	# 静止判定は体幹と頭で見る。手足の小さな転がりで
	# 起き上がりが遅れないようにするため。
	for role in ["pelvis", "spine", "chest", "upper_chest", "head"]:
		if not _physical.has(role):
			continue
		var pb: PhysicalBone3D = _physical[role]
		if pb.linear_velocity.length() > 0.35:
			return false
		if pb.angular_velocity.length() > 0.8:
			return false
	return true


func _classify_pose() -> String:
	# 骨盤の前方（basis.z）と上方向の関係で倒れた姿勢を判定する。
	var front: Vector3 = _record.pelvis_basis.z.normalized()
	var side: Vector3 = _record.pelvis_basis.x.normalized()
	if front.y > 0.5:
		return "supine"
	if front.y < -0.5:
		return "prone"
	if side.y > 0.5:
		return "side_left"
	if side.y < -0.5:
		return "side_right"
	return "other"


func _start_getup_ragdoll() -> void:
	_pose_class = _classify_pose()
	# ルートを骨盤の水平位置へ再配置し、向きは倒れた姿勢から決める。
	var pelvis: Vector3 = _record.pelvis_world
	var spine_dir: Vector3 = _record.head_world - pelvis
	spine_dir.y = 0.0
	var yaw: float = _character.get_node("Visual").rotation.y
	var facing := Vector3(sin(yaw), 0.0, cos(yaw))
	# 横向きでは骨盤の前方、仰向け・うつ伏せでは頭の方向から
	# 起き上がり後の向きを決める。
	var front: Vector3 = _record.pelvis_basis.z
	front.y = 0.0
	if front.length() > 0.3:
		facing = front.normalized()
	elif spine_dir.length() > 0.05:
		spine_dir = spine_dir.normalized()
		facing = spine_dir if _pose_class == "prone" else -spine_dir
	yaw = atan2(facing.x, facing.z)
	# ルートはラグドール中に骨盤へ追従済み。起き上がりクリップ
	# 開始時の骨盤はルート後方0.26mにあるため、フェード中に
	# ルートを前方へ寄せてアニメーションの骨盤を合わせる。
	_getup_root_start = Vector3(pelvis.x, 0.09, pelvis.z)
	_getup_root_end = _getup_root_start + facing * 0.26
	_character.global_position = _getup_root_start
	_character.get_node("Visual").rotation.y = yaw
	_character.velocity = Vector3.ZERO
	state = State.GETUP
	_t = 0.0
	_prev_valid = false
	_character.play_reaction_clip("laytoidle", 1.0)


func _start_getup_anim() -> void:
	_pose_class = "anim"
	state = State.GETUP
	_t = 0.0
	_prev_valid = false
	_character.play_reaction_clip("laytoidle", 1.0)


func _recover() -> void:
	if _simulator:
		_simulator.physical_bones_stop_simulation()
		_simulator.influence = 0.0
		_simulator.active = false
	_character.set_collision_enabled(true)
	_character.secondary.gaze_enabled = _saved_gaze
	_character.secondary.hand_enabled = _saved_hand
	_character.velocity = Vector3.ZERO
	_character.stop_reaction_clip()
	state = State.IDLE
	last_result = {
		"recovery_time_s": snappedf(_elapsed, 0.001),
		"fallen": _fallen,
		"will_fall": _will_fall,
		"pose_class": _pose_class,
		"settle_timeout": _settle_timeout,
		"pelvis_jump_max_m": snappedf(_pelvis_jump_max, 0.001),
		"pelvis_jump_t_s": snappedf(_pelvis_jump_t, 0.001),
		"min_bone_y_m": snappedf(_min_bone_y, 0.001),
		"min_bone": _min_bone_name,
		"min_bone_state": _min_bone_state,
		"final_min_bone_y_m": snappedf(_record.min_bone_y, 0.001) if _record else -1.0,
	}
