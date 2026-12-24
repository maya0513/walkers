extends SkeletonModifier3D
## 脚の近位（股関節・膝）への実行時オフセット補正。
##
## リターゲット後の静止姿勢差を、素材を変更せずに実行時回転で
## 補正する試行用モディファイア。足IKのPROBEより前に実行され、
## 足IK・転換lock・計測は補正後の姿勢を見る。角度は度で、
## hip_pitchは正で脚を前方へ振る（股関節屈曲）、knee_pitchは
## 正で膝を曲げる、hip_rollは正で脚を外へ開く（左右で符号を
## 反転する）、hip_yawは正でつま先を外へ向ける。
## すべて0の体では何もしない。

var character: CharacterBody3D
var thigh_bones: Array[int] = []
var calf_bones: Array[int] = []
var hip_pitch_deg := 0.0
var knee_pitch_deg := 0.0
var hip_roll_deg := 0.0
var hip_yaw_deg := 0.0
# 骨盤位置トラックの成分別スケーリング。中心からの偏差に倍率を掛ける。
var pelvis_bone := -1
var pelvis_center_y := 0.9
var pelvis_xz_scale := 1.0
var pelvis_y_scale := 1.0


func _process_modification() -> void:
	if absf(hip_pitch_deg) < 0.001 and absf(knee_pitch_deg) < 0.001 \
			and absf(hip_roll_deg) < 0.001 and absf(hip_yaw_deg) < 0.001 \
			and absf(pelvis_xz_scale - 1.0) < 0.001 \
			and absf(pelvis_y_scale - 1.0) < 0.001:
		return
	var skeleton := get_skeleton()
	if pelvis_bone >= 0 and (absf(pelvis_xz_scale - 1.0) >= 0.001 \
			or absf(pelvis_y_scale - 1.0) >= 0.001):
		var pelvis_pose := skeleton.get_bone_global_pose(pelvis_bone)
		pelvis_pose.origin.x *= pelvis_xz_scale
		pelvis_pose.origin.z *= pelvis_xz_scale
		pelvis_pose.origin.y = pelvis_center_y \
				+ (pelvis_pose.origin.y - pelvis_center_y) * pelvis_y_scale
		skeleton.set_bone_global_pose(pelvis_bone, pelvis_pose)
	var visual_basis: Basis = character.get_node("Visual").global_transform.basis
	var inv := skeleton.global_transform.basis.inverse()
	var left_axis := (inv * visual_basis.x).normalized()
	var facing_axis := (inv * visual_basis.z).normalized()
	var up_axis := (inv * Vector3.UP).normalized()
	for i in 2:
		var side := 1.0 if i == 0 else -1.0
		var rotation := Quaternion(up_axis, deg_to_rad(hip_yaw_deg) * side) \
				* Quaternion(facing_axis, deg_to_rad(hip_roll_deg) * side) \
				* Quaternion(left_axis, deg_to_rad(hip_pitch_deg))
		var pose := skeleton.get_bone_global_pose(thigh_bones[i])
		pose.basis = Basis(rotation) * pose.basis
		skeleton.set_bone_global_pose(thigh_bones[i], pose)
		if absf(knee_pitch_deg) >= 0.001:
			var knee_rotation := Quaternion(left_axis,
					deg_to_rad(knee_pitch_deg))
			var calf_pose := skeleton.get_bone_global_pose(calf_bones[i])
			calf_pose.basis = Basis(knee_rotation) * calf_pose.basis
			skeleton.set_bone_global_pose(calf_bones[i], calf_pose)
