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

enum Role { PROBE, ALIGN }

const ANKLE_HEIGHT := 0.098  # 平地待機時の足首高さ（reports/summary.mdのh0）
const MAX_CORRECTION := 0.15  # 高さ補正量の上限（m）
const MAX_ALIGN_ANGLE := 0.5236  # 足裏角度補正の上限（30度）
const ALIGN_STRENGTH := 0.85  # 足の転がりを残すため角度補正は最大でもここまで
const DEADBAND_SLOPE := 0.035  # これ未満の傾き（約2度）は平地として無効化する

var role := Role.PROBE
var character: CharacterBody3D
var ik_nodes: Array = []  # TwoBoneIK3D（左右）
var align_nodes: Array = []  # FootIKModifier ALIGN（左右）
var targets: Array = []  # Node3D（左右）
var poles: Array = []  # Node3D（左右）
var foot_bones: Array[int] = []
var align_bone := -1
var align_index := 0
var ball_bone := -1
var align_normal := Vector3.UP

var _weights := [0.0, 0.0]
var _prev_feet: Array[Vector3] = []
var _prev_valid := false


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
	normals[align_index] = (skeleton.global_transform.basis
			* ball_pose.basis.z).normalized()
	character.set("_final_valid", true)


func _probe() -> void:
	var skeleton := get_skeleton()
	var mode: int = character.get("foot_ik_mode")
	var enabled: bool = mode != 0 and character.is_on_floor() \
			and not character.call("is_single_playing")
	var delta := get_physics_process_delta_time()
	var facing: Vector3 = character.get_node("Visual").global_transform.basis.z
	facing.y = 0.0
	facing = facing.normalized()
	var velocity := Vector3(character.velocity.x, 0.0, character.velocity.z)
	var move_dir := velocity.normalized() if velocity.length() > 0.2 else facing
	var space := get_world_3d().direct_space_state

	var feet: Array[Vector3] = []
	for bone in foot_bones:
		var pose := skeleton.get_bone_global_pose(bone)
		feet.append(skeleton.global_transform * pose.origin)

	for i in 2:
		var foot := feet[i]
		var dy := 0.0
		var normal := Vector3.UP
		var target_weight := 0.0
		if enabled:
			var query := PhysicsRayQueryParameters3D.create(
					foot + Vector3.UP * 0.4, foot - Vector3.UP * 0.6)
			query.exclude = [character.get_rid()]
			var hit := space.intersect_ray(query)
			if not hit.is_empty():
				normal = hit["normal"]
				var slope := Vector3.UP.angle_to(normal)
				if slope < deg_to_rad(50.0):
					var ground_y: float = hit["position"].y
					dy = clampf(ground_y + ANKLE_HEIGHT - foot.y,
							-MAX_CORRECTION, MAX_CORRECTION)
					target_weight = _contact_weight(foot, ground_y, i,
							delta, move_dir)
					# 平地の不感帯。傾いた面でのみ効かせ、平地のクリップは
					# 変えない。高さ補正も角度補正も同じ条件で入れる。
					target_weight *= smoothstep(DEADBAND_SLOPE, 0.105, slope)
		var rate := 10.0 if target_weight > _weights[i] else 7.0
		_weights[i] = move_toward(_weights[i], target_weight, rate * delta)
		targets[i].global_position = foot + Vector3(0.0, dy, 0.0)
		poles[i].global_position = Vector3(foot.x,
				character.global_position.y + 0.45, foot.z) + facing * 0.55
		ik_nodes[i].influence = _weights[i]
		align_nodes[i].align_normal = normal
		align_nodes[i].influence = _weights[i] * ALIGN_STRENGTH \
				if mode == 2 else 0.0
	_prev_feet = feet
	_prev_valid = true


# 接地らしさを0..1で返す。地面からの浮き量と、体に対する足の前後速度を使う。
# 接地足は体に対して後方へ動き、遊脚は前方へ振り出される。
func _contact_weight(foot: Vector3, ground_y: float, index: int,
		delta: float, move_dir: Vector3) -> float:
	var lift := foot.y - (ground_y + ANKLE_HEIGHT)
	var height_weight := 1.0 - smoothstep(0.02, 0.10, lift)
	if not _prev_valid or delta <= 0.0:
		return height_weight
	var foot_velocity := (foot - _prev_feet[index]) / delta
	var relative := foot_velocity - Vector3(
			character.velocity.x, 0.0, character.velocity.z)
	var forward := relative.dot(move_dir)
	var velocity_weight := 1.0 - smoothstep(0.0, 0.35, forward)
	return height_weight * velocity_weight
