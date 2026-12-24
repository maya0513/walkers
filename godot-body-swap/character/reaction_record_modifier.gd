extends SkeletonModifier3D
## 反応レイヤーの最終姿勢記録。PhysicalBoneSimulator3Dの後に置き、
## ラグドール適用後の骨盤・頭・足のワールド位置と骨盤の向きを記録する。
## 物理フレームで骨姿勢を読むとアニメーション適用前の姿勢になるため、
## 計測と起き上がり判定はこの記録を使う。

var pelvis_bone := -1
var head_bone := -1
var role_bones: Array[int] = []
var role_names: Array[String] = []
var pelvis_world := Vector3.ZERO
var pelvis_basis := Basis.IDENTITY
var head_world := Vector3.ZERO
var min_bone_y := 0.0
var min_bone_name := ""
var valid := false

func _process_modification() -> void:
	var skeleton := get_skeleton()
	if pelvis_bone < 0:
		return
	var pose := skeleton.get_bone_global_pose(pelvis_bone)
	pelvis_world = skeleton.global_transform * pose.origin
	pelvis_basis = skeleton.global_transform.basis * pose.basis
	if head_bone >= 0:
		head_world = skeleton.global_transform * skeleton.get_bone_global_pose(head_bone).origin
	min_bone_y = INF
	for i in role_bones.size():
		var y: float = (skeleton.global_transform * skeleton.get_bone_global_pose(role_bones[i]).origin).y
		if y < min_bone_y:
			min_bone_y = y
			min_bone_name = role_names[i] if i < role_names.size() else "" 
	valid = true
