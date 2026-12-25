class_name BodySwapCharacter
extends CharacterBody3D
## 体だけを差し替えて同じ制御・同じクリップで動かすキャラクター。
##
## 制御とクリップはgodot-mesh2motion（コミット37ff03f時点）から
## 移植し、体差し替え層だけを追加した。体はMesh2Motionマネキン、
## Rocketbox成人女性、MPFB生成の成人女性の3種で、set_body()で
## 切り替える。制御定数は体によらず同じ値を基準にし、体専用調整
## （移動速度倍率、頭ピッチ補正、押す開始位置）はBODIESの設定で
## 体ごとに持つ。調整の判定基準はREADMEに事前に固定する。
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
const LegOffsetModifierScript := preload("res://character/leg_offset_modifier.gd")
const SecondaryMotionScript := preload("res://character/secondary_motion.gd")
const ReactionLayerScript := preload("res://character/reaction_layer.gd")
const RestCorrectionScript := preload("res://character/rest_correction.gd")

# 体ごとの設定。ankle_heightは待機時の足首高さh0の実測値で、
# 足IKの目標高さと踏み替え目標に使う。yawとvisual_yは体の
# 向きと原点の校正で、制御定数ではない。
# loco_scaleは移動速度の体専用倍率（歩行・走行・後退・横移動・
# しゃがみ・運搬に適用し、押す速度には適用しない）。目標速度と
# ブレンド点を一緒に動かす。head_pitch_degは頭骨のピッチ補正で、
# 正の値で顎を下げる。push_forward_offsetは押す開始位置を前方へ
# 寄せる量（m）で、手IK目標の定義は変えない。
# clip_rest_correctionは、骨名一致で直接適用する体向けの
# 静止姿勢差補正（rest_correction.gd）を有効にするかどうか。
const BODIES := {
	"mesh2motion": {
		"label": "Mesh2Motionマネキン",
		"scene": "res://assets/bodies/mesh2motion.glb",
		"animations": "res://assets/animations/",
		"clip_rest_correction": false,
		"yaw": 0.0, "visual_y": 0.0, "ankle_height": 0.098, "sole_axis": Vector3.BACK,
		"height": 1.83,
		"loco_scale": 1.0, "head_pitch_deg": 0.0, "push_forward_offset": 0.0,
		"leg_hip_pitch_deg": 0.0, "leg_knee_pitch_deg": 0.0,
		"leg_hip_roll_deg": 0.0, "leg_hip_yaw_deg": 0.0,
		"pelvis_xz_scale": 1.0, "pelvis_y_scale": 1.0, "pelvis_center_y": 0.906,
		"foot_lock_strength": 0.0, "foot_lock_max_correction": 0.10,
		"leg_length": 0.84,
		"pelvis": "pelvis",
		"bones": [["thigh_l", "calf_l", "foot_l", "ball_l"],
				["thigh_r", "calf_r", "foot_r", "ball_r"]],
	},
	"rocketbox": {
		"label": "Rocketbox成人女性",
		"scene": "res://assets/bodies/rocketbox-female.glb",
		"animations": "res://assets/animations_retarget/",
		"clip_rest_correction": false,
		"yaw": 0.0, "visual_y": -0.07, "ankle_height": 0.119, "sole_axis": Vector3.FORWARD,
		"height": 1.72,
		"loco_scale": 1.0, "head_pitch_deg": 5.0, "push_forward_offset": 0.13,
		"leg_hip_pitch_deg": -5.0, "leg_knee_pitch_deg": 0.0,
		"leg_hip_roll_deg": 0.0, "leg_hip_yaw_deg": 0.0,
		"pelvis_xz_scale": 0.5, "pelvis_y_scale": 1.25, "pelvis_center_y": 0.911,
		"foot_lock_strength": 0.5, "foot_lock_max_correction": 0.10,
		"leg_length": 0.84,
		"pelvis": "Hips",
		"bones": [["LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes"],
				["RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes"]],
	},
	"rocketbox-facial": {
		"label": "Rocketbox成人女性（facial版）",
		"scene": "res://assets/bodies/rocketbox-female-facial.glb",
		"animations": "res://assets/animations_retarget/",
		"clip_rest_correction": false,
		"yaw": 0.0, "visual_y": 0.0, "ankle_height": 0.119, "sole_axis": Vector3.FORWARD,
		"height": 1.72,
		"loco_scale": 1.0, "head_pitch_deg": 5.0, "push_forward_offset": 0.13,
		"leg_hip_pitch_deg": -5.0, "leg_knee_pitch_deg": 0.0,
		"leg_hip_roll_deg": 0.0, "leg_hip_yaw_deg": 0.0,
		"pelvis_xz_scale": 0.5, "pelvis_y_scale": 1.25, "pelvis_center_y": 0.911,
		"foot_lock_strength": 0.5, "foot_lock_max_correction": 0.10,
		"leg_length": 0.84,
		"pelvis": "Hips",
		"bones": [["LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "LeftToes"],
				["RightUpperLeg", "RightLowerLeg", "RightFoot", "RightToes"]],
	},
	"mpfb": {
		"label": "MPFB成人女性",
		"scene": "res://assets/bodies/mpfb-female.glb",
		"animations": "res://assets/animations/",
		"clip_rest_correction": true,
		"yaw": 0.0, "visual_y": 0.0, "ankle_height": 0.096, "sole_axis": Vector3.BACK,
		"height": 1.62,
		"loco_scale": 1.0, "head_pitch_deg": 0.0, "push_forward_offset": 0.0,
		"leg_hip_pitch_deg": 0.0, "leg_knee_pitch_deg": 0.0,
		"leg_hip_roll_deg": 0.0, "leg_hip_yaw_deg": 0.0,
		"pelvis_xz_scale": 1.0, "pelvis_y_scale": 1.0, "pelvis_center_y": 0.906,
		"foot_lock_strength": 0.0, "foot_lock_max_correction": 0.10,
		"leg_length": 0.84,
		"pelvis": "pelvis",
		"bones": [["thigh_l", "calf_l", "foot_l", "ball_l"],
				["thigh_r", "calf_r", "foot_r", "ball_r"]],
	},
}
const BODY_ORDER := ["mesh2motion", "rocketbox", "mpfb"]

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

var body_id := "mesh2motion"
var ankle_height := 0.098
# 体専用調整の実効値。loco_scaleはBODIESの倍率に計測用の上書き
# （--loco-scale、既定1.0）を掛けたもの。
var loco_scale := 1.0
var loco_scale_override := 1.0
var head_pitch_deg := 0.0
var push_forward_offset := 0.0
# 脚の近位オフセット補正（度）。BODIESの値に計測用上書きを加える。
var leg_hip_pitch_deg := 0.0
var leg_knee_pitch_deg := 0.0
var leg_hip_roll_deg := 0.0
var leg_hip_yaw_deg := 0.0
var leg_offset_override := Vector4.ZERO  # hip_pitch, knee_pitch, hip_roll, hip_yaw
var pelvis_xz_scale := 1.0
var pelvis_y_scale := 1.0
var pelvis_scale_override := Vector2.ONE  # xz, y
var foot_lock_strength := 0.0
var foot_lock_max_correction := 0.10
var foot_lock_override := -1.0  # 負ならBODIESの値
var foot_lock_max_override := -1.0
var move_direction := Vector3.ZERO  # ワールド座標、水平成分のみ使う
var target_speed := 0.0
var heading_fixed := false
var fixed_facing := Vector3(0, 0, -1)
var foot_ik_mode := FootIKMode.FULL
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

var _loco_blend: AnimationNodeBlendSpace1D
var _crouch_blend: AnimationNodeBlendSpace1D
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
var _body_instance: Node3D
var _ik_holder: Node3D
var _ik_targets: Array = []
var _ik_poles: Array = []
# 足裏法線の近似に使う、つま先骨ローカル空間の軸。アニメーション
# 適用後に真上を向く軸は骨の軸規約で体ごとに違うため、設定で持つ。
var _sole_axis_local: Array[Vector3] = [Vector3.BACK, Vector3.BACK]
# 静止姿勢差補正のねじれ補正量。足裏法線の軸の再定義に使う。
var _rest_corrections := {}
# IK適用後の最終姿勢。foot_ik_modifier.gdが毎フレーム記録する。
var _final_feet: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _final_balls: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _final_sole_normals: Array[Vector3] = [Vector3.UP, Vector3.UP]
var _final_valid := false
# 足IK適用前（アニメーション本来）の足首・つま先位置。foot_ik_modifier.gdの
# PROBEが記録し、足滑りの原因切り分け（IK前後の比較）に使う。
var _anim_feet: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _anim_balls: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _anim_valid := false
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
# 二次モーション（視線・手IK・指・表情）。デモ側が注視対象と
# 小道具の位置を設定し、姿勢状態から握り目標を決める。
var secondary: Node3D
# 反応レイヤー（よろけ・転倒・起き上がり）。既定の有効・無効は
# デモ側がモードごとに設定する。
var reaction: Node3D
var carry_box_world_pos := Vector3.ZERO  # 台の上の箱の中心（デモが設定）
var push_crate_world_pos := Vector3.ZERO  # 押す木箱の中心（デモが設定）


func _ready() -> void:
	_collision = $Collision
	_collision.shape = _collision.shape.duplicate()
	_build_animation_tree()
	# 足IKの目標と極は体を替えても使い回す。モディファイア自体は
	# スケルトンの子になるため、体ごとに作り直す。
	_ik_holder = Node3D.new()
	_ik_holder.name = "FootIK"
	add_child(_ik_holder)
	for side in ["Left", "Right"]:
		var target := Node3D.new()
		target.name = "Target" + side
		_ik_holder.add_child(target)
		_ik_targets.append(target)
		var pole := Node3D.new()
		pole.name = "Pole" + side
		_ik_holder.add_child(pole)
		_ik_poles.append(pole)
	# 運搬中の箱。手の間隔に合わせた寸法で胸の前に固定する。
	# 手ごとの位置合わせはしない。寸法と位置は体によらず同じ。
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
	reaction = ReactionLayerScript.new()
	reaction.name = "ReactionLayer"
	add_child(reaction)
	secondary = SecondaryMotionScript.new()
	secondary.name = "SecondaryMotion"
	add_child(secondary)
	set_body(body_id)
	$AnimationTree.animation_finished.connect(_on_animation_finished)


func body_label() -> String:
	return BODIES[body_id]["label"]


# 体を差し替える。制御・クリップ・定数は変えず、体のシーン、
# アニメーションの宛先、足IKの骨だけを替える。姿勢状態は
# 通常姿勢へ戻す。
func set_body(id: String) -> void:
	assert(BODIES.has(id), "unknown body: " + id)
	body_id = id
	var config: Dictionary = BODIES[id]
	ankle_height = config["ankle_height"]
	loco_scale = config["loco_scale"] * loco_scale_override
	head_pitch_deg = config["head_pitch_deg"]
	push_forward_offset = config["push_forward_offset"]
	leg_hip_pitch_deg = config["leg_hip_pitch_deg"] + leg_offset_override.x
	leg_knee_pitch_deg = config["leg_knee_pitch_deg"] + leg_offset_override.y
	leg_hip_roll_deg = config["leg_hip_roll_deg"] + leg_offset_override.z
	leg_hip_yaw_deg = config["leg_hip_yaw_deg"] + leg_offset_override.w
	pelvis_xz_scale = config["pelvis_xz_scale"] * pelvis_scale_override.x
	pelvis_y_scale = config["pelvis_y_scale"] * pelvis_scale_override.y
	foot_lock_strength = config["foot_lock_strength"] \
			if foot_lock_override < 0.0 else foot_lock_override
	foot_lock_max_correction = config["foot_lock_max_correction"] \
			if foot_lock_max_override < 0.0 else foot_lock_max_override
	_apply_loco_scale()
	$AnimationTree.active = false
	if _body_instance:
		$Visual.remove_child(_body_instance)
		_body_instance.free()
		_body_instance = null
	var scene: PackedScene = load(config["scene"])
	_body_instance = scene.instantiate()
	_body_instance.name = "Body"
	_body_instance.rotation.y = config["yaw"]
	_body_instance.position.y = config["visual_y"]
	$Visual.add_child(_body_instance)
	_skeleton = _body_instance.find_child("Skeleton3D", true, false)
	if _skeleton == null:
		_skeleton = _body_instance.find_child("GeneralSkeleton", true, false)
	assert(_skeleton != null, "skeleton not found: " + id)
	for i in 2:
		_sole_axis_local[i] = config["sole_axis"]
	$AnimationPlayer.root_node = NodePath("../Visual/Body")
	$AnimationTree.root_node = NodePath("../Visual/Body")
	_load_library(config)
	if config.get("clip_rest_correction", false):
		# つま先骨のねじれ補正で足裏法線の軸の意味が変わるため、
		# 補正後の骨ローカル座標で同じ向きを指す軸へ置き換える。
		for i in 2:
			var ball_name: String = config["bones"][i][3]
			var c: Quaternion = _rest_corrections.get(
					ball_name, Quaternion.IDENTITY)
			_sole_axis_local[i] = (c.inverse() * config["sole_axis"]).normalized()
	_build_foot_ik(config)
	secondary.setup(self, _skeleton, _body_instance, id, head_pitch_deg)
	reaction.setup(self, _skeleton, id)
	posture = Posture.STAND
	_transition = ""
	_single_name = ""
	_single_done = false
	_jump_single = false
	_step_active = false
	_step_weights = [0.0, 0.0]
	_final_valid = false
	seated_talking = false
	_carry_box.visible = false
	_set_capsule(1.7)
	$AnimationTree.active = true
	_playback = $AnimationTree.get("parameters/playback")


# 体専用の移動速度。基準定数（マネキンの自然速度）にloco_scaleを
# 掛ける。押す速度は歩容の自然速度ではなくゲーム側の定数のため
# 倍率を掛けない。加速・減速・旋回・ジャンプも絶対値のまま。
func walk_speed() -> float:
	return WALK_SPEED * loco_scale


func run_speed() -> float:
	return RUN_SPEED * loco_scale


func back_speed() -> float:
	return BACK_SPEED * loco_scale


func strafe_speed() -> float:
	return STRAFE_SPEED * loco_scale


func crouch_speed() -> float:
	return CROUCH_SPEED * loco_scale


func carry_speed() -> float:
	return CARRY_SPEED * loco_scale


func push_speed() -> float:
	return PUSH_SPEED


# ブレンド点を体専用速度へ合わせる。目標速度だけを変えると歩行
# クリップ単体ではなく待機とのブレンドを再生することになるため、
# 目標速度とブレンド点は必ず一緒に動かす。
func _apply_loco_scale() -> void:
	if _loco_blend == null:
		return
	_loco_blend.max_space = run_speed()
	_loco_blend.set_blend_point_position(1, walk_speed())
	_loco_blend.set_blend_point_position(2, run_speed())
	_crouch_blend.max_space = crouch_speed()
	_crouch_blend.set_blend_point_position(1, crouch_speed())


# クリップを読み、トラックの宛先を現在の体のスケルトンへ書き換える。
# Rocketbox用はリターゲット済みクリップ（骨名がHumanoidプロファイル名）、
# 他の2体は骨名が一致する通常クリップを使う。
func _load_library(config: Dictionary) -> void:
	var metadata = JSON.parse_string(
			FileAccess.get_file_as_string("res://assets/metadata.json"))
	var skel_path := String(_body_instance.get_path_to(_skeleton))
	var library := AnimationLibrary.new()
	for clip in metadata["clips"]:
		var scene: PackedScene = load(config["animations"] + clip["file"])
		var inst = scene.instantiate()
		var player: AnimationPlayer = inst.find_child(
				"AnimationPlayer", true, false)
		var anim: Animation = player.get_animation(
				player.get_animation_list()[0]).duplicate()
		anim.loop_mode = Animation.LOOP_LINEAR if clip["loop"] \
				else Animation.LOOP_NONE
		for track in range(anim.get_track_count() - 1, -1, -1):
			var bone := String(anim.track_get_path(track)).get_slice(":", 1)
			# 体に無い骨のトラックだけ落とす（leaf骨やrootの有無は体で違う）。
			if _skeleton.find_bone(bone) < 0:
				anim.remove_track(track)
			else:
				anim.track_set_path(track, NodePath(skel_path + ":" + bone))
		if config.get("clip_rest_correction", false):
			var clip_skel: Skeleton3D = inst.find_child(
					"Skeleton3D", true, false)
			if clip_skel == null:
				clip_skel = inst.find_child("GeneralSkeleton", true, false)
			_rest_corrections = RestCorrectionScript.apply(
				anim, clip_skel, _skeleton, skel_path)
		library.add_animation(_clip_key(clip["file"]), anim)
		inst.free()
	if $AnimationPlayer.has_animation_library(""):
		$AnimationPlayer.remove_animation_library("")
	$AnimationPlayer.add_animation_library("", library)


func _clip_key(file: String) -> String:
	return file.trim_suffix(".glb").replace("-", "_")


func _build_animation_tree() -> void:
	var loco := AnimationNodeBlendSpace1D.new()
	_loco_blend = loco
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
	_crouch_blend = crouch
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
# 骨名は体の設定から取る。
func _build_foot_ik(config: Dictionary) -> void:
	_skeleton.modifier_callback_mode_process = \
			Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
	# 脚オフセット補正は足IKのPROBEより前に置く。
	var leg_offset = LegOffsetModifierScript.new()
	leg_offset.name = "LegOffset"
	leg_offset.character = self
	leg_offset.hip_pitch_deg = leg_hip_pitch_deg
	leg_offset.knee_pitch_deg = leg_knee_pitch_deg
	leg_offset.hip_roll_deg = leg_hip_roll_deg
	leg_offset.hip_yaw_deg = leg_hip_yaw_deg
	leg_offset.pelvis_bone = _skeleton.find_bone(config["pelvis"])
	leg_offset.pelvis_center_y = config["pelvis_center_y"] - config["visual_y"]
	leg_offset.pelvis_xz_scale = pelvis_xz_scale
	leg_offset.pelvis_y_scale = pelvis_y_scale
	for i in 2:
		leg_offset.thigh_bones.append(_skeleton.find_bone(config["bones"][i][0]))
		leg_offset.calf_bones.append(_skeleton.find_bone(config["bones"][i][1]))
	_skeleton.add_child(leg_offset)
	var probe = FootIKModifierScript.new()
	probe.name = "FootIKProbe"
	probe.role = FootIKModifierScript.Role.PROBE
	probe.character = self
	probe.targets = _ik_targets
	probe.poles = _ik_poles
	probe.ankle_height = ankle_height
	probe.foot_lock_strength = foot_lock_strength
	probe.foot_lock_max_correction = foot_lock_max_correction
	probe.leg_length = config["leg_length"]
	_skeleton.add_child(probe)
	for i in 2:
		var bones: Array = config["bones"][i]
		var ik := TwoBoneIK3D.new()
		ik.name = "FootIK" + ("Left" if i == 0 else "Right")
		ik.setting_count = 1
		ik.set_root_bone_name(0, bones[0])
		ik.set_middle_bone_name(0, bones[1])
		ik.set_end_bone_name(0, bones[2])
		ik.influence = 0.0
		_skeleton.add_child(ik)
		ik.set_target_node(0, ik.get_path_to(_ik_targets[i]))
		ik.set_pole_node(0, ik.get_path_to(_ik_poles[i]))
		probe.ik_nodes.append(ik)
		probe.thigh_bones.append(_skeleton.find_bone(bones[0]))
		probe.foot_bones.append(_skeleton.find_bone(bones[2]))
		probe.ball_bones.append(_skeleton.find_bone(bones[3]))
	for i in 2:
		var bones: Array = config["bones"][i]
		var align = FootIKModifierScript.new()
		align.name = "FootAlign" + ("Left" if i == 0 else "Right")
		align.role = FootIKModifierScript.Role.ALIGN
		align.character = self
		align.align_bone = _skeleton.find_bone(bones[2])
		align.align_index = i
		align.ball_bone = _skeleton.find_bone(bones[3])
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


# 反応レイヤー用の単発クリップ。姿勢状態の制限を受けない。
func play_reaction_clip(clip_name: String, time_scale := 1.0) -> void:
	_play_single(clip_name, time_scale)


func stop_reaction_clip() -> void:
	_single_name = ""
	_playback.travel("fixed" if heading_fixed else "locomotion")


func set_collision_enabled(enabled: bool) -> void:
	_collision.disabled = not enabled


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
	return _transition != "" or is_single_playing() \
			or (reaction != null and reaction.is_active())


func foot_ik_active() -> bool:
	# 着座・押す・遷移中は足IKを切る。腰と座面、手と対象物の関係を優先する。
	return not is_single_playing() and _transition == "" \
			and not (reaction != null and reaction.is_active()) \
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
	return _bone_world_positions([BODIES[body_id]["bones"][0][2],
			BODIES[body_id]["bones"][1][2]])


func anim_foot_world_positions() -> Array[Vector3]:
	if _anim_valid:
		return _anim_feet.duplicate()
	return foot_world_positions()


func bone_world_position(bone_name: String) -> Vector3:
	var pose := _skeleton.get_bone_global_pose(_skeleton.find_bone(bone_name))
	return _skeleton.global_transform * pose.origin


func pelvis_world_position() -> Vector3:
	return bone_world_position(BODIES[body_id]["pelvis"])


func leg_joint_positions(side: int) -> Array[Vector3]:
	var bones: Array = BODIES[body_id]["bones"][side]
	return [bone_world_position(bones[0]), bone_world_position(bones[1]),
			bone_world_position(bones[2])]


func ball_world_positions() -> Array[Vector3]:
	if _final_valid:
		return _final_balls.duplicate()
	return _bone_world_positions([BODIES[body_id]["bones"][0][3],
			BODIES[body_id]["bones"][1][3]])


# 足裏法線の近似。つま先骨の軸規約は体で違うため、静止姿勢で
# 真上を向く軸を設定で持つ（BODIES参照）。
func sole_world_normals() -> Array[Vector3]:
	if _final_valid:
		return _final_sole_normals.duplicate()
	var out: Array[Vector3] = []
	for i in 2:
		var bone_name: String = BODIES[body_id]["bones"][i][3]
		var pose := _skeleton.get_bone_global_pose(_skeleton.find_bone(bone_name))
		out.append((_skeleton.global_transform.basis
				* (pose.basis * _sole_axis_local[i])).normalized())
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
	return global_position + right * side + Vector3(0.0, ankle_height, 0.0)


func _physics_process(delta: float) -> void:
	if reaction != null and reaction.is_active():
		reaction.physics_update(delta)
	var on_floor := is_on_floor()
	if not on_floor:
		velocity.y -= GRAVITY * delta
	elif velocity.y < 0.0:
		velocity.y = -0.5

	var desired := Vector3.ZERO
	if move_direction.length() > 0.01 and not is_single_playing() \
			and _transition == "" \
			and not (reaction != null and reaction.is_active()):
		var cap := target_speed
		match posture:
			Posture.CROUCH:
				cap = minf(cap, crouch_speed())
			Posture.CARRY:
				cap = minf(cap, carry_speed())
			Posture.PUSH:
				cap = minf(cap, push_speed())
			Posture.SEATED:
				cap = 0.0
		desired = move_direction.normalized() * cap
		if posture == Posture.PUSH:
			# 押す間は対象の方向への前進だけ。横・後退入力は進まない。
			var forward := facing_dir()
			desired = forward * maxf(0.0, desired.dot(forward))
	var horizontal := Vector3(velocity.x, 0, velocity.z)
	var rate := ACCELERATION if desired.length() > horizontal.length() else DECELERATION
	if reaction != null and reaction.is_active():
		rate = 5.0  # よろけの押し出しは減速して止まる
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

	if reaction != null and reaction.freeze_root():
		velocity = Vector3.ZERO
	else:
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
			clampf(speed / carry_speed(), 0.0, 1.2))
	$AnimationTree.set("parameters/push/timescale/scale",
			clampf(speed / push_speed(), 0.0, 1.2))
	# 向き固定モードでは、キャラクター局所座標の速度で2軸ブレンドする。
	var local: Vector3 = $Visual.global_transform.basis.inverse() * Vector3(velocity.x, 0, velocity.z)
	$AnimationTree.set("parameters/fixed/blend_position",
			Vector2(local.x / strafe_speed(), local.z / walk_speed()))
	_update_grip()


# 手IKの握り目標を姿勢状態から決める。目標は手首の位置で、
# 掌が小道具の面に来るよう面から少し手前に置く。
func _update_grip() -> void:
	if secondary == null:
		return
	var facing := facing_dir()
	var right := Vector3(facing.z, 0.0, -facing.x)
	secondary.hand_weight_desired = 0.0
	match posture:
		Posture.CARRY:
			# 胸前の箱（Visual局所 (0, 1.02, 0.30)、寸法0.42x0.32x0.28）の
			# 左右側面の上寄り。手首は側面の少し外・上に置く。
			for i in 2:
				var side := 1.0 if i == 0 else -1.0
				secondary.grip_targets[i] = $Visual.global_transform \
						* Vector3(side * 0.24, 1.16, 0.30)
			secondary.finger_curl = 0.55
			secondary.hand_weight_desired = 1.0
		Posture.PUSH:
			# 木箱の手前側の面。掌が面につくよう手首は面の手前に置く。
			var face := push_crate_world_pos - facing * 0.5
			for i in 2:
				var side := 1.0 if i == 0 else -1.0
				secondary.grip_targets[i] = face + right * side * 0.25 \
						+ Vector3(0, 0.75, 0) - facing * 0.10
			secondary.finger_curl = 0.05
			secondary.hand_weight_desired = 1.0
	if _transition == "pickup":
		# 台の上の箱の左右側面。拾う遷移の間だけ合わせる。
		for i in 2:
			var side := 1.0 if i == 0 else -1.0
			secondary.grip_targets[i] = carry_box_world_pos \
					+ right * side * 0.24 + Vector3(0, 0.10, 0)
		secondary.finger_curl = 0.45
		secondary.hand_weight_desired = 1.0
	elif _transition == "drop":
		# 置く遷移では手元の箱（運搬と同じ位置）に合わせる。
		for i in 2:
			var side := 1.0 if i == 0 else -1.0
			secondary.grip_targets[i] = $Visual.global_transform \
					* Vector3(side * 0.24, 1.16, 0.30)
		secondary.finger_curl = 0.45
		secondary.hand_weight_desired = 1.0


func _on_animation_finished(anim_name: StringName) -> void:
	if reaction != null and reaction.is_active():
		reaction.on_clip_finished(String(anim_name))
		return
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
