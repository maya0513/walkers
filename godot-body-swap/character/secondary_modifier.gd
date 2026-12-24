extends SkeletonModifier3D
## 二次モーション用のモディファイア。役割は2つある。
##
## HAND_PROBE は手IKより前に実行され、握り目標（ワールド座標）から
## TwoBoneIK3Dの目標と極を設定し、IK適用前の手位置を記録する。
## FINGER は手IKの後に実行され、指ポーズ（屈曲）を適用して、
## 最終的な手位置を記録する。RECORD は視線モディファイアの後に
## 実行され、頭の向きを記録する。HEAD_PITCH は体専用調整の頭骨
## ピッチ補正で、手IKと視線より前に実行され、二次モーションの
## ON/OFFとは独立に常時有効である。
##
## 計測はこの記録を使う。物理フレームで骨姿勢を読むとアニメーション
## 適用前の姿勢になるためである（foot_ik_modifier.gdと同じ理由）。

enum Role { HAND_PROBE, FINGER, RECORD, HEAD_PITCH }

var role := Role.HAND_PROBE
var manager: Node3D  # secondary_motion.gd
var character: CharacterBody3D
var ik_nodes: Array = []  # TwoBoneIK3D（左右）
var targets: Array = []  # Node3D（左右）
var poles: Array = []  # Node3D（左右）
var arm_bones: Array = []  # [上腕, 前腕, 手] の骨番号（左右）
var finger_bones: Array = []  # 指骨番号の配列（左右）
var head_bone := -1
var head_pitch_deg := 0.0  # 正の値で顎を下げる


func _process_modification() -> void:
	match role:
		Role.HAND_PROBE:
			_hand_probe()
		Role.FINGER:
			_finger()
		Role.RECORD:
			_record_head()
		Role.HEAD_PITCH:
			_head_pitch()


func _bone_world(skeleton: Skeleton3D, bone: int) -> Vector3:
	return skeleton.global_transform \
			* skeleton.get_bone_global_pose(bone).origin


func _hand_probe() -> void:
	var skeleton := get_skeleton()
	var delta := get_physics_process_delta_time()
	var desired: float = manager.hand_weight_desired \
			if manager.hand_enabled else 0.0
	manager.hand_weight = move_toward(
			manager.hand_weight, desired, 5.0 * delta)
	var facing: Vector3 = character.get_node("Visual") \
			.global_transform.basis.z
	facing.y = 0.0
	facing = facing.normalized()
	var right := Vector3(facing.z, 0.0, -facing.x)
	for i in 2:
		var shoulder := _bone_world(skeleton, arm_bones[i][0])
		manager.shoulder_world[i] = shoulder
		var hand := _bone_world(skeleton, arm_bones[i][2])
		manager.hand_pre[i] = hand
		var target: Vector3 = manager.grip_targets[i]
		# 届かない目標は腕長の95%の球面へ寄せる。残差は計測に残る。
		var reach: float = manager.arm_lengths[i] * 0.95
		var offset := target - shoulder
		if offset.length() > reach:
			target = shoulder + offset.normalized() * reach
		targets[i].global_position = target
		# 肘の極は体の後ろ・下・外側。肘の反転を防ぐ。
		var side := 1.0 if i == 0 else -1.0
		poles[i].global_position = shoulder - facing * 0.55 \
				- Vector3.UP * 0.45 + right * side * 0.35
		ik_nodes[i].influence = manager.hand_weight


func _finger() -> void:
	var skeleton := get_skeleton()
	var curl: float = manager.finger_curl * manager.hand_weight \
			if manager.hand_enabled else 0.0
	if curl > 0.001:
		# 屈曲軸は体の左右方向。指先が掌側へ曲がる向きに回す。
		var right_world: Vector3 = character.get_node("Visual") \
				.global_transform.basis.x
		var axis := (skeleton.global_transform.basis.inverse() \
				* right_world).normalized()
		for i in 2:
			for joint in finger_bones[i].size():
				var bone: int = finger_bones[i][joint]
				# 関節ごとに屈曲量を変える（根元0.8、中間1.0、先端0.7）。
				var factor: float = [0.8, 1.0, 0.7][joint % 3]
				var pose := skeleton.get_bone_global_pose(bone)
				pose.basis = Basis(Quaternion(axis, curl * factor)) \
						* pose.basis
				skeleton.set_bone_global_pose(bone, pose)
	for i in 2:
		manager.hand_final[i] = _bone_world(skeleton, arm_bones[i][2])


# 頭骨だけを体の左右軸まわりに回す。首骨は体によって鎖骨の親に
# なるため回さず、腕・手・足には触れない。
func _head_pitch() -> void:
	if head_bone < 0 or absf(head_pitch_deg) < 0.001:
		return
	var skeleton := get_skeleton()
	var left_world: Vector3 = character.get_node("Visual") \
			.global_transform.basis.x
	var axis := (skeleton.global_transform.basis.inverse() \
			* left_world).normalized()
	var pose := skeleton.get_bone_global_pose(head_bone)
	pose.basis = Basis(Quaternion(axis, deg_to_rad(head_pitch_deg))) \
			* pose.basis
	skeleton.set_bone_global_pose(head_bone, pose)


func _record_head() -> void:
	var skeleton := get_skeleton()
	if head_bone < 0:
		return
	var pose := skeleton.get_bone_global_pose(head_bone)
	manager.head_world = skeleton.global_transform * pose.origin
	# 頭骨の+Zが顔の向き（3体とも静止姿勢で確認済み）。
	manager.head_forward = (skeleton.global_transform.basis \
			* pose.basis.z).normalized()
