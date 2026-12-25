extends RefCounted
## クリップ側と体側の静止姿勢差を、回転キーへ焼き込む実行時補正。
##
## 骨名一致で直接適用する体では、静止姿勢の差がそのまま残る。
## 特に、取り込み時に不変として除去された回転トラック（鎖骨・
## 脊柱等）では体の静止回転が残り、腕が横後方へ伸びる。
## ここでは複製済みAnimationに対して次を行う。素材は変更しない。
##
## 1. 欠けた回転トラックへ、クリップ側の静止回転を補う。
## 2. 骨軸まわりのねじれ差（twist）だけを各キーへ適用する。
##    骨方向の差（swing）は捨て、関節位置は保存する。
##
## ねじれ補正Cは、静止姿勢の全体回転差分Tからswing成分を
## 取り除いたもので、主子骨への方向を軸とする回転になる。
## 目標の全体姿勢は「クリップの全体姿勢に自分のねじれだけを
## 掛けたもの」で、ローカルキーでは親補償付きで
## q' = C_parent^-1 * q * C_bone となる。欠けたトラックの
## 補充値も同じ形で、qの代わりにクリップ側静止回転を使う。
##
## 骨盤・頭・脊柱03は補充のみでねじれを入れない。骨盤に
## ねじれを入れると脚の付け根位置が動き、頭では視線の前方
## 定義が変わり、脊柱03は鎖骨の分岐点で肩位置が動くため。
## rootは座標変換の意味を持ち得るため対象外。位置トラックと
## スケールトラックは触らない。

# 主子骨。ねじれの軸はこの骨への方向で定義する。子順に
# 依存しないよう明示する。指03とballは子が無いため、
# 親からその骨への方向を軸とする。
const PRIMARY_CHILD := {
	"spine_01": "spine_02", "spine_02": "spine_03", "neck_01": "head",
	"clavicle_l": "upperarm_l", "clavicle_r": "upperarm_r",
	"upperarm_l": "lowerarm_l", "upperarm_r": "lowerarm_r",
	"lowerarm_l": "hand_l", "lowerarm_r": "hand_r",
	"hand_l": "middle_01_l", "hand_r": "middle_01_r",
	"thigh_l": "calf_l", "thigh_r": "calf_r",
	"calf_l": "foot_l", "calf_r": "foot_r",
	"foot_l": "ball_l", "foot_r": "ball_r",
	"index_01_l": "index_02_l", "index_02_l": "index_03_l",
	"index_01_r": "index_02_r", "index_02_r": "index_03_r",
	"middle_01_l": "middle_02_l", "middle_02_l": "middle_03_l",
	"middle_01_r": "middle_02_r", "middle_02_r": "middle_03_r",
	"ring_01_l": "ring_02_l", "ring_02_l": "ring_03_l",
	"ring_01_r": "ring_02_r", "ring_02_r": "ring_03_r",
	"pinky_01_l": "pinky_02_l", "pinky_02_l": "pinky_03_l",
	"pinky_01_r": "pinky_02_r", "pinky_02_r": "pinky_03_r",
	"thumb_01_l": "thumb_02_l", "thumb_02_l": "thumb_03_l",
	"thumb_01_r": "thumb_02_r", "thumb_02_r": "thumb_03_r",
}

# ねじれ補正の対象骨。ここに無い骨は補充のみで、Cは恒等。
const TWIST_BONES := [
	"spine_01", "spine_02", "neck_01",
	"clavicle_l", "clavicle_r", "upperarm_l", "upperarm_r",
	"lowerarm_l", "lowerarm_r", "hand_l", "hand_r",
	"index_01_l", "index_02_l", "index_03_l",
	"index_01_r", "index_02_r", "index_03_r",
	"middle_01_l", "middle_02_l", "middle_03_l",
	"middle_01_r", "middle_02_r", "middle_03_r",
	"ring_01_l", "ring_02_l", "ring_03_l",
	"ring_01_r", "ring_02_r", "ring_03_r",
	"pinky_01_l", "pinky_02_l", "pinky_03_l",
	"pinky_01_r", "pinky_02_r", "pinky_03_r",
	"thumb_01_l", "thumb_02_l", "thumb_03_l",
	"thumb_01_r", "thumb_02_r", "thumb_03_r",
	"thigh_l", "thigh_r", "calf_l", "calf_r",
	"foot_l", "foot_r", "ball_l", "ball_r",
]

# この角度未満のねじれはノイズとして入れない。
const MIN_TWIST_DEG := 2.0


static func _rest_quat(skel: Skeleton3D, bone: int) -> Quaternion:
	return skel.get_bone_rest(bone).basis.orthonormalized() \
			.get_rotation_quaternion().normalized()


static func _global_rest(skel: Skeleton3D, bone: int) -> Quaternion:
	var chain: Array[int] = []
	var b := bone
	while b >= 0:
		chain.append(b)
		b = skel.get_bone_parent(b)
	var q := Quaternion.IDENTITY
	for i in range(chain.size() - 1, -1, -1):
		q = (q * _rest_quat(skel, chain[i])).normalized()
	return q


static func _axis(skel: Skeleton3D, bone_name: String) -> Vector3:
	var bone := skel.find_bone(bone_name)
	if PRIMARY_CHILD.has(bone_name):
		var child := skel.find_bone(PRIMARY_CHILD[bone_name])
		if child >= 0:
			var offset := skel.get_bone_rest(child).origin
			if offset.length() > 0.0001:
				return offset.normalized()
	# 子が無い骨（ball、指03）は親からその骨への方向を軸とする。
	var origin := skel.get_bone_rest(bone).origin
	if origin.length() < 0.0001:
		return Vector3.UP
	return (_rest_quat(skel, bone).inverse() * origin.normalized()).normalized()


# 骨ごとのねじれ補正Cを計算する。クリップ側と体側の両方に
# ある骨だけを対象とし、それ以外は恒等として扱う。
static func _twist_corrections(clip_skel: Skeleton3D,
		body_skel: Skeleton3D) -> Dictionary:
	var corrections := {}
	for bone_name in TWIST_BONES:
		var clip_bone := clip_skel.find_bone(bone_name)
		var body_bone := body_skel.find_bone(bone_name)
		if clip_bone < 0 or body_bone < 0:
			continue
		var diff := (_global_rest(clip_skel, clip_bone).inverse()
				* _global_rest(body_skel, body_bone)).normalized()
		var axis := _axis(body_skel, bone_name)
		var swung := (diff * axis).normalized()
		var swing := Quaternion(axis, swung)
		var twist := (swing.inverse() * diff).normalized()
		# 軸まわりの回転として再構成し、数値誤差を持ち込まない。
		var angle := 2.0 * atan2(
				Vector3(twist.x, twist.y, twist.z).dot(axis), twist.w)
		if absf(rad_to_deg(angle)) < MIN_TWIST_DEG:
			continue
		corrections[bone_name] = Quaternion(axis, angle)
	return corrections


static func _parent_correction(corrections: Dictionary,
		body_skel: Skeleton3D, bone_name: String) -> Quaternion:
	var bone := body_skel.find_bone(bone_name)
	if bone < 0:
		return Quaternion.IDENTITY
	var parent := body_skel.get_bone_parent(bone)
	if parent < 0:
		return Quaternion.IDENTITY
	return corrections.get(body_skel.get_bone_name(parent), Quaternion.IDENTITY)


# 複製済みAnimationの回転キーへ補正を焼き込み、欠けた回転
# トラックを補う。skel_pathはトラック宛先のスケルトンへの
# パス（補充トラックの宛先に使う）。
static func apply(anim: Animation, clip_skel: Skeleton3D,
		body_skel: Skeleton3D, skel_path: String) -> Dictionary:
	if clip_skel == null or body_skel == null:
		return {}
	var corrections := _twist_corrections(clip_skel, body_skel)
	var have := {}
	for track in anim.get_track_count():
		if anim.track_get_type(track) != Animation.TYPE_ROTATION_3D:
			continue
		var path := anim.track_get_path(track)
		if path.get_subname_count() == 0:
			continue
		var bone_name := String(path.get_subname(0))
		have[bone_name] = true
		if body_skel.find_bone(bone_name) < 0 \
				or clip_skel.find_bone(bone_name) < 0:
			continue
		var parent_c := _parent_correction(corrections, body_skel, bone_name)
		var bone_c: Quaternion = corrections.get(bone_name, Quaternion.IDENTITY)
		if parent_c.is_equal_approx(Quaternion.IDENTITY) \
				and bone_c.is_equal_approx(Quaternion.IDENTITY):
			continue
		var prev := Quaternion.IDENTITY
		for key in anim.track_get_key_count(track):
			var q: Quaternion = anim.track_get_key_value(track, key)
			var corrected := (parent_c.inverse() * q.normalized() * bone_c).normalized()
			# 半球の連続性を保ち、ブレンドのポップを避ける。
			if key > 0 and corrected.dot(prev) < 0.0:
				corrected = -corrected
			prev = corrected
			anim.track_set_key_value(track, key, corrected)
	# 欠けた回転トラックへクリップ側の静止回転を補う。
	for bone in body_skel.get_bone_count():
		var bone_name := body_skel.get_bone_name(bone)
		if bone_name == "root" or bone_name == "Root":
			continue
		var clip_bone := clip_skel.find_bone(bone_name)
		if clip_bone < 0 or have.has(bone_name):
			continue
		var parent_c := _parent_correction(corrections, body_skel, bone_name)
		var bone_c: Quaternion = corrections.get(bone_name, Quaternion.IDENTITY)
		var value := (parent_c.inverse() * _rest_quat(clip_skel, clip_bone)
				* bone_c).normalized()
		var track := anim.add_track(Animation.TYPE_ROTATION_3D)
		anim.track_set_path(track, NodePath(skel_path + ":" + bone_name))
		anim.track_set_interpolation_type(track, Animation.INTERPOLATION_LINEAR)
		anim.rotation_track_insert_key(track, 0.0, value)
		if anim.length > 0.0:
			anim.rotation_track_insert_key(track, anim.length, value)
	return corrections
