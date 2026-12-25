extends Node3D
## 二次モーション（視線・手IK・指ポーズ・表情）の試行。
##
## Godot標準のモディファイア（LookAtModifier3D、TwoBoneIK3D）と
## 薄い接続コードで組む。体ごとの骨名の違いは下のプロファイルで
## 吸収し、共通ロジックは役割（首・頭・目・腕・指）だけを見る。
## 役割が欠ける体では、その機能だけが無効になる。
##
## 揺れ物は、3体とも髪の骨チェーンが無いため未検証である
## （hair_availableは常にfalse）。骨追加は素材制作になるため、
## この試行では行わない。
##
## 各機能は個別にON/OFFできる。OFF時はモディファイアの影響度を
## 0にするため、ベースラインの姿勢に戻る。

const ModifierScript := preload("res://character/secondary_modifier.gd")

# 体ごとの骨名プロファイル。armsは[鎖骨, 上腕, 前腕, 手]、
# fingersは指骨を関節順に並べたもの（左右）。
const PROFILES := {
	"mesh2motion": {
		"neck": "neck_01", "head": "head", "eyes": [],
		"arms": [["clavicle_l", "upperarm_l", "lowerarm_l", "hand_l"],
				["clavicle_r", "upperarm_r", "lowerarm_r", "hand_r"]],
		"fingers": [
			["index_01_l", "index_02_l", "index_03_l",
				"middle_01_l", "middle_02_l", "middle_03_l",
				"ring_01_l", "ring_02_l", "ring_03_l",
				"pinky_01_l", "pinky_02_l", "pinky_03_l",
				"thumb_01_l", "thumb_02_l", "thumb_03_l"],
			["index_01_r", "index_02_r", "index_03_r",
				"middle_01_r", "middle_02_r", "middle_03_r",
				"ring_01_r", "ring_02_r", "ring_03_r",
				"pinky_01_r", "pinky_02_r", "pinky_03_r",
				"thumb_01_r", "thumb_02_r", "thumb_03_r"]],
	},
	"rocketbox": {
		"neck": "Neck", "head": "Head",
		"eyes": ["LeftEye", "RightEye"],
		"arms": [["LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand"],
				["RightShoulder", "RightUpperArm", "RightLowerArm",
					"RightHand"]],
		"fingers": [
			["LeftIndexProximal", "LeftIndexIntermediate", "LeftIndexDistal",
				"LeftMiddleProximal", "LeftMiddleIntermediate",
				"LeftMiddleDistal",
				"LeftRingProximal", "LeftRingIntermediate", "LeftRingDistal",
				"LeftLittleProximal", "LeftLittleIntermediate",
				"LeftLittleDistal",
				"LeftThumbMetacarpal", "LeftThumbProximal",
				"LeftThumbDistal"],
			["RightIndexProximal", "RightIndexIntermediate",
				"RightIndexDistal",
				"RightMiddleProximal", "RightMiddleIntermediate",
				"RightMiddleDistal",
				"RightRingProximal", "RightRingIntermediate",
				"RightRingDistal",
				"RightLittleProximal", "RightLittleIntermediate",
				"RightLittleDistal",
				"RightThumbMetacarpal", "RightThumbProximal",
				"RightThumbDistal"]],
	},
	"mpfb": {
		"neck": "neck_01", "head": "head", "eyes": [],
		"arms": [["clavicle_l", "upperarm_l", "lowerarm_l", "hand_l"],
				["clavicle_r", "upperarm_r", "lowerarm_r", "hand_r"]],
		"fingers": [
			["index_01_l", "index_02_l", "index_03_l",
				"middle_01_l", "middle_02_l", "middle_03_l",
				"ring_01_l", "ring_02_l", "ring_03_l",
				"pinky_01_l", "pinky_02_l", "pinky_03_l",
				"thumb_01_l", "thumb_02_l", "thumb_03_l"],
			["index_01_r", "index_02_r", "index_03_r",
				"middle_01_r", "middle_02_r", "middle_03_r",
				"ring_01_r", "ring_02_r", "ring_03_r",
				"pinky_01_r", "pinky_02_r", "pinky_03_r",
				"thumb_01_r", "thumb_02_r", "thumb_03_r"]],
	},
}
# rocketbox-facialはrocketboxと同じ骨格。
const PROFILE_ALIASES := {"rocketbox-facial": "rocketbox"}

# 表情プリセット。シェイプキー名への重み辞書。
const EXPRESSIONS := {
	"neutral": {},
	# 眉と口角を主手がかり、頬と目を補助として強める。個別キーは
	# 1.00以下、主手がかりは0.90以下に収める（READMEの判定基準）。
	"smile": {
		"AK_44_MouthSmileLeft": 0.9, "AK_45_MouthSmileRight": 0.9,
		"AK_07_CheekSquintLeft": 0.85, "AK_08_CheekSquintRight": 0.85,
		"AK_19_EyeSquintLeft": 0.45, "AK_20_EyeSquintRight": 0.45,
		"AA_VI_12_I": 0.35,
	},
	"surprise": {
		"AK_03_BrowInnerUp": 0.9,
		"AK_04_BrowOuterUpLeft": 0.85, "AK_05_BrowOuterUpRight": 0.85,
		"AK_21_EyeWideLeft": 0.85, "AK_22_EyeWideRight": 0.85,
		"AK_25_JawOpen": 0.5,
		"AK_32_MouthFunnel": 0.35,
	},
	"angry": {
		"AK_01_BrowDownLeft": 0.9, "AK_02_BrowDownRight": 0.9,
		"AK_19_EyeSquintLeft": 0.75, "AK_20_EyeSquintRight": 0.75,
		"AK_07_CheekSquintLeft": 0.4, "AK_08_CheekSquintRight": 0.4,
		"AK_30_MouthFrownLeft": 0.75, "AK_31_MouthFrownRight": 0.75,
		"AK_27_MouthClose": 0.85,
		"AK_38_MouthPucker": 0.3,
	},
	"sad": {
		"AK_03_BrowInnerUp": 0.9,
		"AK_30_MouthFrownLeft": 0.9, "AK_31_MouthFrownRight": 0.9,
		"AK_19_EyeSquintLeft": 0.35, "AK_20_EyeSquintRight": 0.35,
		"AK_27_MouthClose": 0.35,
	},
}
const BLINK_KEYS := ["AK_09_EyeBlinkLeft", "AK_10_EyeBlinkRight"]
const MOUTH_KEYS := {"AK_25_JawOpen": 0.7, "AA_VI_10_aa": 0.6}

var gaze_enabled := true
var hand_enabled := true
var face_enabled := true
var hair_enabled := true
var hair_available := false  # 髪骨チェーンが無いため常にfalse
var face_available := false
var gaze_available := false
var hand_available := false

# 視線の注視対象（ワールド座標）。デモ側が毎フレーム設定する。
var gaze_target_pos := Vector3.ZERO
var gaze_has_target := false
# 手IKの握り目標（ワールド座標、左右）と重み。キャラクター側が
# 姿勢状態から設定する。
var grip_targets: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var hand_weight_desired := 0.0
var hand_weight := 0.0
var finger_curl := 0.0  # 指の屈曲量（rad、関節あたり）
# 表情。presetはEXPRESSIONSのキー、mouth_levelは音量連動の口開き
# （0..1、リップシンクではない）。blink_overrideは0以上でまばたき量を
# 直接指定する（録画の決定的なタイムライン用）。
var expression_preset := "neutral"
var mouth_level := 0.0
var blink_override := -1.0

# 計測用の記録（secondary_modifier.gdが書く）。
var hand_pre: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var hand_final: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var shoulder_world: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var head_world := Vector3.ZERO
var head_forward := Vector3(0, 0, 1)
var arm_lengths := [0.0, 0.0]

var _character: CharacterBody3D
var _skeleton: Skeleton3D
var _holder: Node3D
var _gaze_node: Node3D
var _gaze_modifiers: Array = []  # [モディファイア, ON時の影響度]
var _face_mesh: MeshInstance3D
var _blend_index := {}  # シェイプキー名 -> 番号
var _blend_current := {}  # シェイプキー名 -> 現在の重み
var _elapsed := 0.0
var _next_blink := 2.0
var _blink_t := -1.0


func setup(character: CharacterBody3D, skeleton: Skeleton3D,
		body_instance: Node3D, body_id: String,
		head_pitch_deg := 0.0) -> void:
	_character = character
	_skeleton = skeleton
	var profile_id: String = PROFILE_ALIASES.get(body_id, body_id)
	var profile: Dictionary = PROFILES[profile_id]
	if _holder:
		_holder.free()
	_holder = Node3D.new()
	_holder.name = "Secondary"
	character.add_child(_holder)
	_gaze_node = Node3D.new()
	_gaze_node.name = "GazeTarget"
	_gaze_node.top_level = true
	_holder.add_child(_gaze_node)
	_gaze_modifiers.clear()
	hand_weight = 0.0
	hand_weight_desired = 0.0
	# 体専用調整の頭ピッチ補正。手IKと視線より前に置き、補正後の
	# 姿勢から視線が対象へ向けるようにする。補正量0の体では作らない。
	if absf(head_pitch_deg) >= 0.001:
		var pitch = ModifierScript.new()
		pitch.name = "HeadPitch"
		pitch.role = ModifierScript.Role.HEAD_PITCH
		pitch.manager = self
		pitch.character = character
		pitch.head_bone = skeleton.find_bone(profile["head"])
		pitch.head_pitch_deg = head_pitch_deg
		skeleton.add_child(pitch)
	_build_hand(profile)
	_build_gaze(profile)
	_build_face(body_instance)
	# 頭の向きの記録は視線モディファイアの後に置く。
	var record = ModifierScript.new()
	record.name = "SecondaryRecord"
	record.role = ModifierScript.Role.RECORD
	record.manager = self
	record.character = character
	record.head_bone = skeleton.find_bone(profile["head"])
	skeleton.add_child(record)


func _build_hand(profile: Dictionary) -> void:
	var probe = ModifierScript.new()
	probe.name = "HandIKProbe"
	probe.role = ModifierScript.Role.HAND_PROBE
	probe.manager = self
	probe.character = _character
	_skeleton.add_child(probe)
	hand_available = true
	for i in 2:
		var arm_names: Array = profile["arms"][i]
		var bones: Array[int] = []
		for bone_name in arm_names:
			bones.append(_skeleton.find_bone(bone_name))
		if bones.has(-1):
			hand_available = false
		probe.arm_bones.append([bones[1], bones[2], bones[3]])
		# 腕長は静止姿勢の骨間距離から測る。
		var upper := _skeleton.get_bone_global_pose(bones[1]).origin
		var lower := _skeleton.get_bone_global_pose(bones[2]).origin
		var hand := _skeleton.get_bone_global_pose(bones[3]).origin
		var scale := _skeleton.global_transform.basis.get_scale().x
		arm_lengths[i] = (upper.distance_to(lower)
				+ lower.distance_to(hand)) * scale
		var target := Node3D.new()
		target.name = "HandTarget" + ("Left" if i == 0 else "Right")
		target.top_level = true
		_holder.add_child(target)
		var pole := Node3D.new()
		pole.name = "HandPole" + ("Left" if i == 0 else "Right")
		pole.top_level = true
		_holder.add_child(pole)
		probe.targets.append(target)
		probe.poles.append(pole)
		var ik := TwoBoneIK3D.new()
		ik.name = "HandIK" + ("Left" if i == 0 else "Right")
		ik.setting_count = 1
		ik.set_root_bone_name(0, arm_names[1])
		ik.set_middle_bone_name(0, arm_names[2])
		ik.set_end_bone_name(0, arm_names[3])
		ik.influence = 0.0
		_skeleton.add_child(ik)
		ik.set_target_node(0, ik.get_path_to(target))
		ik.set_pole_node(0, ik.get_path_to(pole))
		probe.ik_nodes.append(ik)
	var finger = ModifierScript.new()
	finger.name = "FingerPose"
	finger.role = ModifierScript.Role.FINGER
	finger.manager = self
	finger.character = _character
	for i in 2:
		var bones: Array[int] = []
		for bone_name in profile["fingers"][i]:
			var bone := _skeleton.find_bone(bone_name)
			if bone >= 0:
				bones.append(bone)
		finger.finger_bones.append(bones)
		finger.arm_bones.append(probe.arm_bones[i])
	_skeleton.add_child(finger)


func _build_gaze(profile: Dictionary) -> void:
	# 首→頭→目の順に、角度制限を付けて注視対象へ向ける。
	# 影響度で分担し、3つをフルで重ねて回し過ぎにならないようにする。
	var neck := _add_look_at("GazeNeck", profile["neck"], 0.45,
			deg_to_rad(30.0), deg_to_rad(18.0),
			SkeletonModifier3D.BONE_AXIS_PLUS_Z)
	var head := _add_look_at("GazeHead", profile["head"], 0.75,
			deg_to_rad(40.0), deg_to_rad(24.0),
			SkeletonModifier3D.BONE_AXIS_PLUS_Z)
	gaze_available = neck != null and head != null
	for eye_name in profile["eyes"]:
		# 眼球骨は+Yが前方（静止姿勢で確認済み）。
		_add_look_at("Gaze" + eye_name, eye_name, 0.6,
				deg_to_rad(20.0), deg_to_rad(14.0),
				SkeletonModifier3D.BONE_AXIS_PLUS_Y)


func _add_look_at(node_name: String, bone_name: String,
		influence: float, primary_limit: float,
		secondary_limit: float, forward_axis: int) -> LookAtModifier3D:
	if _skeleton.find_bone(bone_name) < 0:
		return null
	var modifier := LookAtModifier3D.new()
	modifier.name = node_name
	modifier.bone_name = bone_name
	modifier.forward_axis = forward_axis
	modifier.primary_rotation_axis = Vector3.AXIS_Y
	modifier.use_secondary_rotation = true
	modifier.use_angle_limitation = true
	modifier.set_primary_limit_angle(primary_limit)
	modifier.set_primary_damp_threshold(primary_limit * 0.7)
	modifier.set_secondary_limit_angle(secondary_limit)
	modifier.set_secondary_damp_threshold(secondary_limit * 0.7)
	modifier.duration = 0.25
	modifier.influence = 0.0
	_skeleton.add_child(modifier)
	modifier.set_target_node(modifier.get_path_to(_gaze_node))
	_gaze_modifiers.append([modifier, influence])
	return modifier


func _build_face(body_instance: Node3D) -> void:
	_face_mesh = null
	_blend_index.clear()
	_blend_current.clear()
	face_available = false
	var stack: Array = [body_instance]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node is MeshInstance3D and node.mesh \
				and node.mesh.get_blend_shape_count() > 0:
			for i in node.mesh.get_blend_shape_count():
				var key_name := String(node.mesh.get_blend_shape_name(i))
				if key_name.begins_with("AK_") \
						or key_name.begins_with("AA_"):
					_face_mesh = node
					_blend_index[key_name] = i
					_blend_current[key_name] = 0.0
		for child in node.get_children():
			stack.append(child)
	face_available = _face_mesh != null and not _blend_index.is_empty()


func _physics_process(delta: float) -> void:
	_elapsed += delta
	# 視線の注視対象を平滑化して追う。対象が無いときは影響度を落とす。
	if gaze_has_target:
		if _gaze_node.global_position == Vector3.ZERO:
			_gaze_node.global_position = gaze_target_pos
		_gaze_node.global_position = _gaze_node.global_position.lerp(
				gaze_target_pos, minf(1.0, 8.0 * delta))
	for entry in _gaze_modifiers:
		var modifier: LookAtModifier3D = entry[0]
		var desired: float = entry[1] \
				if gaze_enabled and gaze_has_target else 0.0
		modifier.influence = move_toward(
				modifier.influence, desired, 4.0 * delta)
	_update_face(delta)


func _update_face(delta: float) -> void:
	if not face_available:
		return
	var target_weights := {}
	if face_enabled:
		var preset: Dictionary = EXPRESSIONS.get(expression_preset, {})
		for key_name in preset:
			target_weights[key_name] = preset[key_name]
		for key_name in MOUTH_KEYS:
			target_weights[key_name] = maxf(
					target_weights.get(key_name, 0.0),
					clampf(mouth_level, 0.0, 1.0) * MOUTH_KEYS[key_name])
		var blink := _blink_amount(delta)
		for key_name in BLINK_KEYS:
			target_weights[key_name] = maxf(
					target_weights.get(key_name, 0.0), blink)
	for key_name in _blend_current:
		var desired: float = target_weights.get(key_name, 0.0)
		var current: float = move_toward(
				_blend_current[key_name], desired, 6.0 * delta)
		_blend_current[key_name] = current
		_face_mesh.set_blend_shape_value(_blend_index[key_name], current)


# まばたき量（0..1）。通常時は2〜5秒間隔、閉眼は約0.25秒。
# 間隔は決定的な列にして、入力再生と録画で再現する。
func _blink_amount(delta: float) -> float:
	if blink_override >= 0.0:
		return clampf(blink_override, 0.0, 1.0)
	if _blink_t < 0.0 and _elapsed >= _next_blink:
		_blink_t = 0.0
	if _blink_t >= 0.0:
		_blink_t += delta / 0.25
		if _blink_t >= 1.0:
			_blink_t = -1.0
			_next_blink = _elapsed + 2.0 \
					+ fmod(_elapsed * 1.618, 3.0)
			return 0.0
		return sin(_blink_t * PI)
	return 0.0


# 視線の角度誤差（度）。頭の向きと注視対象への方向の差。
func gaze_error_deg() -> float:
	if not gaze_has_target:
		return -1.0
	var to_target := gaze_target_pos - head_world
	if to_target.length() < 0.01:
		return -1.0
	return rad_to_deg(head_forward.angle_to(to_target.normalized()))
