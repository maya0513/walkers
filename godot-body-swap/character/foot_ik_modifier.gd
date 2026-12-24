extends SkeletonModifier3D
## 足IK試行のモディファイア。役割は2つある。
##
## PROBE はアニメーション適用直後、IKより前に実行され、アニメーション本来の
## 足首位置からレイキャストで地面高さと法線を取り、TwoBoneIK3Dの目標と
## 重みを設定する。水平位置は変えず、高さだけを合わせる。
## ALIGN はIKの後に実行され、足骨の向きを地面法線へ寄せる。
##
## 接地している足だけに効かせる。遊脚、空中、単発動作中は重みを落とす。
## 平地では不感帯により元のクリップをほぼ邪魔しない。
##
## 方向転換のLOCKでは、転換中に接地した足を部分的にワールド固定する
## （位置と向き）。STEPではキャラクターが用意した踏み替え目標へ足を
## 運ぶ。どちらも足IKがOFFのときは効かない。
##
## 接地足水平固定（ソフトフットロック）は、直進中も含めて接地した
## 足を部分的にワールド固定する。補正量に上限を設け、脚が伸び切る
## 場合と接地が終わった場合は解除する。転換LOCKが優先し、単発動作・
## 着座・押す・反応中はfoot_ik_active()により無効になる。

enum Role { PROBE, ALIGN }

# 平地待機時の足首高さ。体ごとに違うためcharacter.gdが設定する。
var ankle_height := 0.098
const MAX_CORRECTION := 0.15  # 高さ補正量の上限（m）
const MAX_ALIGN_ANGLE := 0.5236  # 足裏角度補正の上限（30度）
const ALIGN_STRENGTH := 0.85  # 足の転がりを残すため角度補正は最大でもここまで
const DEADBAND_SLOPE := 0.035  # これ未満の傾き（約2度）は平地として無効化する
const LOCK_STRENGTH := 0.75  # 完全固定ではなく部分的に寄せる
const LOCK_MAX_AGE := 0.7  # 固定の持続上限（秒）
const LOCK_MAX_DIST := 0.5  # アニメーション本来の足位置との距離上限（m）

var role := Role.PROBE
var character: CharacterBody3D
var ik_nodes: Array = []  # TwoBoneIK3D（左右）
var align_nodes: Array = []  # FootIKModifier ALIGN（左右）
var targets: Array = []  # Node3D（左右）
var poles: Array = []  # Node3D（左右）
var foot_bones: Array[int] = []
var ball_bones: Array[int] = []
var thigh_bones: Array[int] = []
# 接地足水平固定の設定。character.gdが体ごとに設定する。
var foot_lock_strength := 0.0
var foot_lock_max_correction := 0.10
var leg_length := 0.84
var align_bone := -1
var align_index := 0
var ball_bone := -1
var align_normal := Vector3.UP
# ALIGN用。足の向きを寄せる先のワールド方位と強さ（LOCKとSTEP）。
var align_yaw := 0.0
var align_yaw_strength := 0.0

var _weights := [0.0, 0.0]
var _prev_feet: Array[Vector3] = []
var _prev_valid := false
# LOCKの状態（PROBE側）。固定するのは片足だけ。
var _lock_foot := -1
var _lock_pos := Vector3.ZERO
var _lock_yaw := 0.0
var _lock_age := 0.0
var _lock_weight := 0.0
# 接地足水平固定の状態（左右独立）。
var _flock_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _flock_yaw := [0.0, 0.0]
var _flock_age := [0.0, 0.0]
var _flock_weight := [0.0, 0.0]
var _flock_active := [false, false]


func _process_modification() -> void:
	if role == Role.ALIGN:
		_align()
	else:
		_probe()


func _align() -> void:
	var skeleton := get_skeleton()
	if influence > 0.001 and align_bone >= 0:
		var normal_local := (skeleton.global_transform.basis.inverse()
				* align_normal).normalized()
		var angle := Vector3.UP.angle_to(normal_local)
		if angle >= 0.001:
			var axis := Vector3.UP.cross(normal_local).normalized()
			var rotation := Quaternion(axis,
					minf(angle, MAX_ALIGN_ANGLE) * influence)
			var pose := skeleton.get_bone_global_pose(align_bone)
			pose.basis = Basis(rotation) * pose.basis
			skeleton.set_bone_global_pose(align_bone, pose)
	if align_yaw_strength > 0.001 and align_bone >= 0:
		# 足首→つま先の方位を、固定した方位へ部分的に戻す。
		var foot_pose := skeleton.get_bone_global_pose(align_bone)
		var ball_pose := skeleton.get_bone_global_pose(ball_bone)
		var dir := ball_pose.origin - foot_pose.origin
		var current_yaw := atan2(dir.x, dir.z)
		var skeleton_yaw := atan2(
				skeleton.global_transform.basis.z.x,
				skeleton.global_transform.basis.z.z)
		var desired_local := align_yaw - skeleton_yaw
		var correction := angle_difference(current_yaw, desired_local) \
				* align_yaw_strength
		foot_pose.basis = Basis(Quaternion(Vector3.UP, correction)) \
				* foot_pose.basis
		skeleton.set_bone_global_pose(align_bone, foot_pose)
	_record_final_pose(skeleton)


# IK適用後の最終姿勢をキャラクターへ記録する。物理フレームで骨姿勢を
# 読むとアニメーション適用前の姿勢になるため、計測はこの記録を使う。
func _record_final_pose(skeleton: Skeleton3D) -> void:
	var feet: Array = character.get("_final_feet")
	var balls: Array = character.get("_final_balls")
	var normals: Array = character.get("_final_sole_normals")
	var foot_pose := skeleton.get_bone_global_pose(align_bone)
	feet[align_index] = skeleton.global_transform * foot_pose.origin
	var ball_pose := skeleton.get_bone_global_pose(ball_bone)
	balls[align_index] = skeleton.global_transform * ball_pose.origin
	var sole_axis: Array = character.get("_sole_axis_local")
	normals[align_index] = (skeleton.global_transform.basis
			* (ball_pose.basis * sole_axis[align_index])).normalized()
	character.set("_final_valid", true)


func _probe() -> void:
	var skeleton := get_skeleton()
	var mode: int = character.get("foot_ik_mode")
	var enabled: bool = mode != 0 and character.is_on_floor() \
			and character.call("foot_ik_active")
	var delta := get_physics_process_delta_time()
	var facing: Vector3 = character.get_node("Visual").global_transform.basis.z
	facing.y = 0.0
	facing = facing.normalized()
	var velocity := Vector3(character.velocity.x, 0.0, character.velocity.z)
	var move_dir := velocity.normalized() if velocity.length() > 0.2 else facing
	var space := get_world_3d().direct_space_state

	var feet: Array[Vector3] = []
	var balls: Array[Vector3] = []
	for i in 2:
		var pose := skeleton.get_bone_global_pose(foot_bones[i])
		feet.append(skeleton.global_transform * pose.origin)
		var ball_pose := skeleton.get_bone_global_pose(ball_bones[i])
		balls.append(skeleton.global_transform * ball_pose.origin)
	# IK適用前の位置を記録する（足滑りの原因切り分け用）。
	var anim_feet: Array = character.get("_anim_feet")
	var anim_balls: Array = character.get("_anim_balls")
	for i in 2:
		anim_feet[i] = feet[i]
		anim_balls[i] = balls[i]
	character.set("_anim_valid", true)

	# 接地らしさと地面情報を先に集める。LOCKの開始判定に両足分が要る。
	var contacts := [0.0, 0.0]
	var dys := [0.0, 0.0]
	var normals: Array[Vector3] = [Vector3.UP, Vector3.UP]
	var slope_weights := [0.0, 0.0]
	if enabled:
		for i in 2:
			var foot := feet[i]
			var query := PhysicsRayQueryParameters3D.create(
					foot + Vector3.UP * 0.4, foot - Vector3.UP * 0.6)
			query.exclude = [character.get_rid()]
			var hit := space.intersect_ray(query)
			if hit.is_empty():
				continue
			var normal: Vector3 = hit["normal"]
			var slope := Vector3.UP.angle_to(normal)
			if slope >= deg_to_rad(50.0):
				continue
			var ground_y: float = hit["position"].y
			normals[i] = normal
			dys[i] = clampf(ground_y + ankle_height - foot.y,
					-MAX_CORRECTION, MAX_CORRECTION)
			contacts[i] = _contact_weight(foot, ground_y, i, delta, move_dir)
			# 平地の不感帯。傾いた面でのみ効かせ、平地のクリップは
			# 変えない。高さ補正も角度補正も同じ条件で入れる。
			slope_weights[i] = contacts[i] \
					* smoothstep(DEADBAND_SLOPE, 0.105, slope)

	_update_lock(enabled, feet, balls, contacts, delta)
	_update_foot_lock(enabled, feet, balls, contacts, delta)
	var step_targets: Array = character.get("_step_targets")
	var step_weights: Array = character.get("_step_weights")

	for i in 2:
		var foot := feet[i]
		var target_pos := foot + Vector3(0.0, dys[i], 0.0)
		var target_weight: float = slope_weights[i]
		var pole_dir := facing
		var yaw_strength := 0.0
		if enabled and step_weights[i] > 0.001:
			# STEP: 踏み替え目標へ足を運ぶ。
			target_pos = step_targets[i]
			target_weight = maxf(target_weight, step_weights[i])
			align_nodes[i].align_yaw = character.get("_step_yaw")
			yaw_strength = step_weights[i] * 0.8 if mode == 2 else 0.0
			pole_dir = Vector3(sin(align_nodes[i].align_yaw), 0.0,
					cos(align_nodes[i].align_yaw))
		elif enabled and _flock_active[i] and _flock_weight[i] > 0.001 \
				and i != _lock_foot:
			# 接地足水平固定: 補正量に上限を付けた部分固定。
			var correction := Vector3(_flock_pos[i].x - target_pos.x, 0.0,
					_flock_pos[i].z - target_pos.z)
			if correction.length() > foot_lock_max_correction:
				correction = correction.normalized() \
						* foot_lock_max_correction
			target_pos += correction * foot_lock_strength * _flock_weight[i]
			target_weight = maxf(target_weight, _flock_weight[i] * 0.9)
			align_nodes[i].align_yaw = _flock_yaw[i]
			yaw_strength = foot_lock_strength * _flock_weight[i] \
					if mode == 2 else 0.0
			pole_dir = Vector3(sin(_flock_yaw[i]), 0.0, cos(_flock_yaw[i]))
		elif enabled and i == _lock_foot and _lock_weight > 0.001:
			# LOCK: 接地足の位置と向きを部分的にワールド固定する。
			var locked := Vector3(_lock_pos.x, target_pos.y, _lock_pos.z)
			target_pos = target_pos.lerp(locked,
					LOCK_STRENGTH * _lock_weight)
			target_weight = maxf(target_weight, _lock_weight * 0.9)
			align_nodes[i].align_yaw = _lock_yaw
			yaw_strength = LOCK_STRENGTH * _lock_weight \
					if mode == 2 else 0.0
			pole_dir = Vector3(sin(_lock_yaw), 0.0, cos(_lock_yaw))
		align_nodes[i].align_yaw_strength = yaw_strength
		var rate := 10.0 if target_weight > _weights[i] else 7.0
		_weights[i] = move_toward(_weights[i], target_weight, rate * delta)
		targets[i].global_position = target_pos
		poles[i].global_position = Vector3(target_pos.x,
				character.global_position.y + 0.45, target_pos.z) \
				+ pole_dir * 0.55
		ik_nodes[i].influence = _weights[i]
		align_nodes[i].align_normal = normals[i]
		align_nodes[i].influence = _weights[i] * ALIGN_STRENGTH \
				if mode == 2 else 0.0
	_prev_feet = feet
	_prev_valid = true


# LOCKの開始・継続・解除。転換中に接地した片足だけを固定する。
func _update_lock(enabled: bool, feet: Array[Vector3],
		balls: Array[Vector3], contacts: Array, delta: float) -> void:
	# TurnMode.LOCK=3, COMBINED=5（character.gdのenumと対応）
	var turn_mode: int = character.get("turn_mode")
	var turning: bool = enabled and turn_mode in [3, 5] \
			and absf(character.get("_yaw_error")) > deg_to_rad(12.0)
	if _lock_foot >= 0:
		_lock_age += delta
		var foot := feet[_lock_foot]
		var dist := Vector2(foot.x - _lock_pos.x,
				foot.z - _lock_pos.z).length()
		if contacts[_lock_foot] < 0.25 or _lock_age > LOCK_MAX_AGE \
				or dist > LOCK_MAX_DIST or not turning:
			_lock_weight = move_toward(_lock_weight, 0.0, 8.0 * delta)
			if _lock_weight <= 0.001:
				_lock_foot = -1
		else:
			_lock_weight = move_toward(_lock_weight, 1.0, 12.0 * delta)
		return
	_lock_weight = 0.0
	if not turning:
		return
	var best := -1
	for i in 2:
		if contacts[i] > 0.6 and (best < 0 or contacts[i] > contacts[best]):
			best = i
	if best >= 0:
		_lock_foot = best
		_lock_pos = feet[best]
		var dir := balls[best] - feet[best]
		_lock_yaw = atan2(dir.x, dir.z)
		_lock_age = 0.0
		_lock_weight = 0.0



# 接地足水平固定の開始・継続・解除。接地らしさが高い足を捕捉し、
# 接地が終わる、持続上限を超える、脚が伸び切る場合は解除する。
func _update_foot_lock(enabled: bool, feet: Array[Vector3],
		balls: Array[Vector3], contacts: Array, delta: float) -> void:
	var skeleton := get_skeleton()
	# 転換中は転換LOCKに任せ、直進の接地足固定は解除する。
	var turning: bool = absf(character.get("_yaw_error")) > deg_to_rad(12.0)
	for i in 2:
		if not enabled or foot_lock_strength <= 0.001 or turning:
			_flock_active[i] = false
			_flock_weight[i] = 0.0
			continue
		if _flock_active[i]:
			_flock_age[i] += delta
			var dist := Vector2(feet[i].x - _flock_pos[i].x,
					feet[i].z - _flock_pos[i].z).length()
			var hip := skeleton.global_transform \
					* skeleton.get_bone_global_pose(thigh_bones[i]).origin
			var reach := hip.distance_to(_flock_pos[i])
			if contacts[i] < 0.25 or _flock_age[i] > LOCK_MAX_AGE \
					or dist > LOCK_MAX_DIST or reach > leg_length * 0.98:
				_flock_weight[i] = move_toward(_flock_weight[i], 0.0,
						8.0 * delta)
				if _flock_weight[i] <= 0.001:
					_flock_active[i] = false
			else:
				_flock_weight[i] = move_toward(_flock_weight[i], 1.0,
						12.0 * delta)
		elif contacts[i] > 0.6:
			_flock_active[i] = true
			_flock_pos[i] = feet[i]
			var dir := balls[i] - feet[i]
			_flock_yaw[i] = atan2(dir.x, dir.z)
			_flock_age[i] = 0.0
			_flock_weight[i] = 0.0

# 接地らしさを0..1で返す。地面からの浮き量と、体に対する足の前後速度を使う。
# 接地足は体に対して後方へ動き、遊脚は前方へ振り出される。
func _contact_weight(foot: Vector3, ground_y: float, index: int,
		delta: float, move_dir: Vector3) -> float:
	var lift := foot.y - (ground_y + ankle_height)
	var height_weight := 1.0 - smoothstep(0.02, 0.10, lift)
	if not _prev_valid or delta <= 0.0:
		return height_weight
	var foot_velocity := (foot - _prev_feet[index]) / delta
	var relative := foot_velocity - Vector3(
			character.velocity.x, 0.0, character.velocity.z)
	var forward := relative.dot(move_dir)
	var velocity_weight := 1.0 - smoothstep(0.0, 0.35, forward)
	return height_weight * velocity_weight
