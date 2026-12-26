extends Node3D
## 移動はモーションマッチング、日常動作は状態機械＋専用クリップ＋IKで
## 賄うキャラクター。体はRocketbox成人女性1体。
##
## 姿勢の所有者は常に1つで、MM（ACCADデータベースをRocketbox骨格へ
## 実行時リターゲット）、日常動作クリップ、状態機械対照（速度ブレンド）の
## どれか1つが姿勢を作る。受け渡し時は慣性化オフセットで差を消す。
## ルート権威も常に1つで、移動中はMMのroot変位、日常動作中は動作側が
## 位置と向きを持つ。
##
## キャラクターは移動方向と目標速度（と任意で固定する体の向き）だけを
## 受け取る。カメラと入力は持たない。位置は仮想root（地面上の点）で、
## 向きはfacing_yaw。日常動作はrequest_*で指示し、速度が落ちるまで
## ラッチされる。

const FRAME_RATE := 30.0
const SEARCH_INTERVAL_FRAMES := 6  # 60fps物理で10Hz
const CANDIDATE_STRIDE := 2
const FUTURE_HORIZONS := [0.17, 0.33, 0.5]
const FEATURE_GROUPS := 9
const WALK_SPEED := 1.05
const RUN_SPEED := 4.2
const CROUCH_SPEED := 0.56
const CARRY_SPEED := 0.63
const PUSH_SPEED := 0.20
const ACCELERATION := 8.0
const DECELERATION := 10.0
const TURN_RATE := deg_to_rad(360.0)
const ANKLE_HEIGHT := 0.119
const VISUAL_Y := -0.07
var head_pitch_deg := 0.0
const PUSH_FORWARD_OFFSET := 0.13
const REQUEST_MAX_SPEED := 0.3
const REQUEST_TIMEOUT := 3.0

var inertial_tau := 0.18
var root_inertial_tau := 0.05
var traj_weight := 1.2
var foot_pos_weight := 0.35
var foot_vel_weight := 0.35
var root_weight := 1.0
var continuation_bonus := 1.0
var search_threads := 8
var foot_ik_enabled := true
var hand_ik_enabled := true

# "hybrid"（MM＋日常動作）、"mm"（MMのみ）、"state"（状態機械＋日常動作）
var mode := "hybrid"
var desired_velocity := Vector3.ZERO
var desired_facing_yaw := 0.0
var has_desired_facing := false
var facing_yaw := 0.0
var velocity := Vector3.ZERO
var yaw_rate := 0.0
var ankle_left := Vector3.ZERO
var ankle_right := Vector3.ZERO
var wrist_left := Vector3.ZERO
var wrist_right := Vector3.ZERO
var head_position := Vector3.ZERO
var pelvis_position := Vector3.ZERO
var posture := "stand"  # stand / crouch / carry / push / seated
var push_crate_pos := Vector3.ZERO
var push_crate_yaw := 0.0
var push_delta := Vector3.ZERO
var debug_hand_target := Vector3.ZERO
var debug_hand_fk := Vector3.ZERO
var debug_skel_transform := Transform3D.IDENTITY  # 直近フレームで木箱を進めた量

# 計測用
var switch_events: Array = []
var transition_events: Array = []  # 受け渡しの跳び {kind, root_jump, yaw_jump_deg}
var search_count := 0
var search_total_usec := 0
var search_max_usec := 0
var physics_frames := 0
var pose_jump_samples: Array = []
var pose_normal_samples: Array = []
var root_jump_samples: Array = []
var yaw_jump_samples: Array = []
var request_timeouts := 0
var action_log: Array = []

# ACCADデータベース
var _meta: Dictionary = {}
var _data := PackedFloat32Array()
var _stride := 0
var _acc_bones: Array = []
var _clips: Array = []
var _clip_by_name := {}
var _cand_clip := PackedInt32Array()
var _cand_frame := PackedInt32Array()
var _cand_features := PackedVector3Array()
var _desired_features: Array = []
var _chunk_costs := PackedFloat32Array()
var _chunk_indices := PackedInt32Array()
var _clip_index := 0
var _frame := 0.0
var _yaw_offset := 0.0
var _prev_root_pos := Vector2.ZERO
var _prev_root_yaw := 0.0
var _search_timer := 0
var _time := 0.0
var _last_switch_time := 0.0
var _dwell_times: Array = []
var _root_vel_offset := Vector3.ZERO

# Rocketbox骨格
var _skeleton: Skeleton3D
var _body_instance: Node3D
var _bone_count := 0
var _rest_quats: Array = []  # ローカル静止回転
var _rest_pos: Array = []
var _rest_global_quats: Array = []
var _acc_to_target: Array = []  # ACCAD骨index -> Rocketbox骨index（-1は無し）
var _hips_bone := -1
var _display_quats: Array = []
var _display_hips := Vector3.ZERO
var _offset_quats: Array = []
var _offset_hips := Vector3.ZERO
var _has_display := false

# 日常動作クリップ（名前 -> {anim, loop, tracks: [{bone, type, track}]})
var _action_clips := {}
var _action_name := ""
var _action_time := 0.0
var _action_loop := false
var _transition := ""  # sit_enter / sit_exit / pickup / drop
var _anchor_pos := Vector3.ZERO
var _anchor_yaw := 0.0
var _anchor_from_pos := Vector3.ZERO
var _anchor_from_yaw := 0.0
var _pending: Dictionary = {}
var _pending_age := 0.0
var _measure_transition := false
var _fk_valid := false
var _carry_box: MeshInstance3D
var _state_vel := Vector3.ZERO
var _state_clip_times := {"idle_subtle": 0.0, "walk_female": 0.0, "run_female": 0.0,
		"crouch_idle": 0.0, "crouch_walk": 0.0, "walk_carry": 0.0, "push": 0.0}

# IK
var _ik_holder: Node3D
var _foot_targets: Array = []
var _foot_poles: Array = []
var _foot_ik: Array = []
var _hand_targets: Array = []
var _hand_poles: Array = []
var _hand_ik: Array = []
var _foot_lock_pos: Array = [Vector3.ZERO, Vector3.ZERO]
var _foot_lock_active := [false, false]

const ACC_TO_HUMANOID := {
	"Hips": "Hips", "ToSpine": "Spine", "Spine": "Chest",
	"Spine1": "UpperChest", "Neck": "Neck", "Head": "Head",
	"LeftShoulder": "LeftShoulder", "LeftArm": "LeftUpperArm",
	"LeftForeArm": "LeftLowerArm", "LeftHand": "LeftHand",
	"RightShoulder": "RightShoulder", "RightArm": "RightUpperArm",
	"RightForeArm": "RightLowerArm", "RightHand": "RightHand",
	"LeftUpLeg": "LeftUpperLeg", "LeftLeg": "LeftLowerLeg",
	"LeftFoot": "LeftFoot", "LeftToeBase": "LeftToes",
	"RightUpLeg": "RightUpperLeg", "RightLeg": "RightLowerLeg",
	"RightFoot": "RightFoot", "RightToeBase": "RightToes",
}

const ACTION_CLIP_FILES := {
	"idle_subtle": ["idle-subtle.glb", true],
	"walk_female": ["walk-female.glb", true],
	"run_female": ["run-female.glb", true],
	"crouch_idle": ["crouch-idle.glb", true],
	"crouch_walk": ["crouch-walk.glb", true],
	"sitting_enter": ["sitting-enter.glb", false],
	"sitting_exit": ["sitting-exit.glb", false],
	"sitting_idle": ["sitting-idle.glb", true],
	"sitting_talking": ["sitting-talking.glb", true],
	"push": ["push.glb", true],
	"walk_carry": ["walk-carry.glb", true],
	"pickup_table": ["pickup-table.glb", false],
}


func setup() -> void:
	_meta = JSON.parse_string(FileAccess.get_file_as_string("res://assets/database.json"))
	_stride = int(_meta["frame_stride"])
	_acc_bones = _meta["bones"]
	_clips = _meta["clips"]
	for i in _clips.size():
		_clip_by_name[_clips[i]["name"]] = i
	_data = FileAccess.get_file_as_bytes("res://assets/database.bin").to_float32_array()
	_build_body()
	_load_action_clips()
	_build_candidates()
	reset_character(Vector3.ZERO, 0.0)


func reset_character(pos: Vector3, yaw: float) -> void:
	position = pos
	facing_yaw = yaw
	rotation.y = yaw
	desired_velocity = Vector3.ZERO
	desired_facing_yaw = yaw
	has_desired_facing = false
	velocity = Vector3.ZERO
	_state_vel = Vector3.ZERO
	yaw_rate = 0.0
	posture = "stand"
	_action_name = ""
	_transition = ""
	_pending = {}
	_search_timer = 0
	_has_display = false
	_offset_quats.clear()
	_offset_hips = Vector3.ZERO
	_foot_lock_active = [false, false]
	_fk_valid = false
	if _carry_box:
		_carry_box.visible = false
	_start_clip(_clip_by_name["stand"], 10.0, false)
	_apply_pose(0.0)


func set_input(vel: Vector3, facing: float, use_facing: bool) -> void:
	desired_velocity = Vector3(vel.x, 0.0, vel.z)
	desired_facing_yaw = facing
	has_desired_facing = use_facing


func dwell_times() -> Array:
	return _dwell_times


func current_clip_name() -> String:
	if _action_name != "":
		return _action_name
	return _clips[_clip_index]["name"]


func current_frame() -> float:
	return _frame


func is_busy() -> bool:
	return _transition != "" or not _pending.is_empty()


func refresh_fk() -> void:
	if _has_display:
		_update_fk()


# --- 日常動作のリクエスト（速度が落ちるまでラッチする） ---

func request_crouch(enabled: bool) -> bool:
	if mode == "mm":
		return false
	if enabled and posture == "stand":
		return _request({"kind": "crouch_on"})
	if not enabled and posture == "crouch":
		return _request({"kind": "crouch_off"})
	return false


func request_sit(anchor_pos: Vector3, anchor_yaw: float) -> bool:
	if mode == "mm" or posture != "stand":
		return false
	return _request({"kind": "sit", "pos": anchor_pos, "yaw": anchor_yaw})


func request_stand() -> bool:
	if mode == "mm" or posture != "seated":
		return false
	return _request({"kind": "stand_up"})


func request_push(crate_pos: Vector3, crate_yaw: float) -> bool:
	if mode == "mm" or posture != "stand":
		return false
	return _request({"kind": "push_on", "pos": crate_pos, "yaw": crate_yaw})


func stop_push() -> bool:
	if posture != "push":
		return false
	_end_action("push_off")
	posture = "stand"
	return true


func request_carry() -> bool:
	if mode == "mm" or posture != "stand":
		return false
	return _request({"kind": "carry_on"})


func drop_carry() -> bool:
	if posture != "carry":
		return false
	_transition = "drop"
	_start_action("pickup_table", false)
	return true


func _request(req: Dictionary) -> bool:
	if _transition != "" or not _pending.is_empty():
		return false
	_pending = req
	_pending_age = 0.0
	_try_pending()
	return true


func _try_pending() -> void:
	if _pending.is_empty():
		return
	var speed := Vector2(velocity.x, velocity.z).length()
	# 着座と押すは整列先が決まっているため、停止していれば開始する。
	if speed > REQUEST_MAX_SPEED and _pending_age < REQUEST_TIMEOUT:
		return
	if _pending_age >= REQUEST_TIMEOUT and speed > REQUEST_MAX_SPEED:
		request_timeouts += 1
		action_log.append({"kind": _pending["kind"], "result": "timeout", "time": _time})
		_pending = {}
		return
	var req := _pending
	_pending = {}
	match req["kind"]:
		"crouch_on":
			posture = "crouch"
			_capture_offset_for_action("crouch_idle")
			action_log.append({"kind": "crouch_on", "result": "started", "time": _time})
		"crouch_off":
			posture = "stand"
			_resume_locomotion("crouch_off")
		"sit":
			_transition = "sit_enter"
			_anchor_pos = req["pos"]
			_anchor_yaw = req["yaw"]
			_anchor_from_pos = position
			_anchor_from_yaw = facing_yaw
			_start_action("sitting_enter", false)
			action_log.append({"kind": "sit", "result": "started", "time": _time})
		"stand_up":
			_transition = "sit_exit"
			_anchor_from_pos = position
			_anchor_from_yaw = facing_yaw
			_start_action("sitting_exit", false)
			action_log.append({"kind": "stand_up", "result": "started", "time": _time})
		"push_on":
			posture = "push"
			push_crate_pos = req["pos"]
			push_crate_yaw = req["yaw"]
			# 手が届く位置まで開始位置を寄せる（体専用調整）。
			var forward := Vector3(-sin(facing_yaw), 0, -cos(facing_yaw))
			position += forward * PUSH_FORWARD_OFFSET
			_capture_offset_for_action("push")
			action_log.append({"kind": "push_on", "result": "started", "time": _time})
		"carry_on":
			_transition = "pickup"
			_start_action("pickup_table", false)
			action_log.append({"kind": "carry_on", "result": "started", "time": _time})


func _start_action(name: String, loop: bool) -> void:
	_capture_offset_for_action(name)
	_action_name = name
	_action_time = 0.0
	_action_loop = loop


func _end_action(kind: String) -> void:
	_action_name = ""
	_resume_locomotion(kind)


func _resume_locomotion(kind: String) -> void:
	# 動作終了姿勢を初期姿勢としてMM検索を即時に1回強制実行する。
	if mode == "hybrid":
		# 終了姿勢から待機クリップへ慣性化でつなぎ、検索は次tickから。
		#  staleな移動クリップの特徴量で即時検索すると向きが跳ぶため。
		_start_clip(_clip_by_name["stand"], 10.0, true)
		_search_timer = 0
		_record_transition("mm")
	action_log.append({"kind": kind, "result": "resumed", "time": _time})


# --- 体とクリップの構築 ---

func _build_body() -> void:
	var scene: PackedScene = load("res://assets/bodies/rocketbox-female.glb")
	_body_instance = scene.instantiate()
	_body_instance.name = "Body"
	_body_instance.position.y = VISUAL_Y
	# Rocketbox体は+Z向きのため、進行方向（-Z）へ180度回す
	_body_instance.rotation.y = PI
	add_child(_body_instance)
	_skeleton = _body_instance.find_child("Skeleton3D", true, false)
	if _skeleton == null:
		_skeleton = _body_instance.find_child("GeneralSkeleton", true, false)
	assert(_skeleton != null, "skeleton not found")
	_skeleton.modifier_callback_mode_process = \
			Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
	_bone_count = _skeleton.get_bone_count()
	for i in _bone_count:
		var rest := _skeleton.get_bone_rest(i)
		_rest_quats.append(rest.basis.get_rotation_quaternion().normalized())
		_rest_pos.append(rest.origin)
	# 静止姿勢の全体回転（親をたどる）
	_rest_global_quats.resize(_bone_count)
	for i in _bone_count:
		var parent := _skeleton.get_bone_parent(i)
		if parent < 0:
			_rest_global_quats[i] = _rest_quats[i]
		else:
			_rest_global_quats[i] = (_rest_global_quats[parent] * _rest_quats[i]).normalized()
	_hips_bone = _skeleton.find_bone("Hips")
	for acc in _acc_bones:
		var humanoid: String = ACC_TO_HUMANOID.get(acc["name"], "")
		_acc_to_target.append(_skeleton.find_bone(humanoid) if humanoid != "" else -1)
	# 運搬中の箱
	_carry_box = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.38, 0.32, 0.28)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.65, 0.5, 0.35)
	box.material = mat
	_carry_box.mesh = box
	_carry_box.position = Vector3(0, 0.99, -0.31)
	_carry_box.visible = false
	add_child(_carry_box)
	_build_ik()


func _build_ik() -> void:
	_ik_holder = Node3D.new()
	_ik_holder.name = "IKTargets"
	add_child(_ik_holder)
	var legs := [["LeftUpperLeg", "LeftLowerLeg", "LeftFoot"],
			["RightUpperLeg", "RightLowerLeg", "RightFoot"]]
	var arms := [["LeftUpperArm", "LeftLowerArm", "LeftHand"],
			["RightUpperArm", "RightLowerArm", "RightHand"]]
	for i in 2:
		var target := Node3D.new()
		target.name = "FootTarget" + str(i)
		_ik_holder.add_child(target)
		_foot_targets.append(target)
		var pole := Node3D.new()
		pole.name = "FootPole" + str(i)
		_ik_holder.add_child(pole)
		_foot_poles.append(pole)
		var ik := TwoBoneIK3D.new()
		ik.name = "FootIK" + str(i)
		ik.setting_count = 1
		ik.set_root_bone_name(0, legs[i][0])
		ik.set_middle_bone_name(0, legs[i][1])
		ik.set_end_bone_name(0, legs[i][2])
		ik.influence = 0.0
		_skeleton.add_child(ik)
		ik.set_target_node(0, ik.get_path_to(target))
		ik.set_pole_node(0, ik.get_path_to(pole))
		_foot_ik.append(ik)
	for i in 2:
		var target := Node3D.new()
		target.name = "HandTarget" + str(i)
		_ik_holder.add_child(target)
		_hand_targets.append(target)
		var pole := Node3D.new()
		pole.name = "HandPole" + str(i)
		_ik_holder.add_child(pole)
		_hand_poles.append(pole)
		var ik := TwoBoneIK3D.new()
		ik.name = "HandIK" + str(i)
		ik.setting_count = 1
		ik.set_root_bone_name(0, arms[i][0])
		ik.set_middle_bone_name(0, arms[i][1])
		ik.set_end_bone_name(0, arms[i][2])
		ik.influence = 0.0
		_skeleton.add_child(ik)
		ik.set_target_node(0, ik.get_path_to(target))
		ik.set_pole_node(0, ik.get_path_to(pole))
		_hand_ik.append(ik)


func _load_action_clips() -> void:
	for name in ACTION_CLIP_FILES:
		var file: String = ACTION_CLIP_FILES[name][0]
		var scene: PackedScene = load("res://assets/animations/" + file)
		var inst = scene.instantiate()
		var player: AnimationPlayer = inst.find_child("AnimationPlayer", true, false)
		var anim: Animation = player.get_animation(player.get_animation_list()[0]).duplicate()
		var tracks: Array = []
		for track in anim.get_track_count():
			var bone := String(anim.track_get_path(track)).get_slice(":", 1)
			var bone_index := _skeleton.find_bone(bone)
			if bone_index < 0:
				continue
			tracks.append({"bone": bone_index, "type": anim.track_get_type(track),
					"track": track})
		_action_clips[name] = {"anim": anim, "loop": ACTION_CLIP_FILES[name][1],
				"tracks": tracks, "length": anim.length}
		inst.free()


# --- 姿勢サンプラ（全てRocketbox骨のローカル回転＋Hips位置を返す） ---

func _rest_pose() -> Array:
	return [_rest_quats.duplicate(), _rest_pos[_hips_bone]]


func _sample_mm_pose(clip_index: int, frame_f: float) -> Array:
	var clip: Dictionary = _clips[clip_index]
	var count := int(clip["frame_count"])
	var f0 := clampi(int(floor(frame_f)), 0, count - 1)
	var f1 := mini(f0 + 1, count - 1)
	var t := clampf(frame_f - floor(frame_f), 0.0, 1.0)
	var base0 := (int(clip["start_frame"]) + f0) * _stride
	var base1 := (int(clip["start_frame"]) + f1) * _stride
	var hips_rel := Vector3(
		lerpf(_data[base0], _data[base1], t),
		lerpf(_data[base0 + 1], _data[base1 + 1], t),
		lerpf(_data[base0 + 2], _data[base1 + 2], t))
	# ACCAD全体回転
	var acc_global: Array = []
	for b in _acc_bones.size():
		var o := 3 + b * 4
		var q0 := Quaternion(_data[base0 + o], _data[base0 + o + 1],
				_data[base0 + o + 2], _data[base0 + o + 3])
		var q1 := Quaternion(_data[base1 + o], _data[base1 + o + 1],
				_data[base1 + o + 2], _data[base1 + o + 3])
		if q0.dot(q1) < 0.0:
			q1 = -q1
		var q := q0.slerp(q1, t).normalized()
		var parent := int(_acc_bones[b]["parent"])
		if parent < 0:
			acc_global.append(q)
		else:
			acc_global.append((acc_global[parent] * q).normalized())
	# 静止姿勢基準の差分としてRocketbox骨格へ移す。
	# ACCAD静止全体回転は単位行列なので、目標全体回転は
	# acc_global * 目標静止全体回転になる。
	var quats := _rest_quats.duplicate()
	var target_global := _rest_global_quats.duplicate()
	# 親が子より前に来る順序で処理する（骨index順は概ねその順序だが保証しない）
	var order: Array = []
	for b in _acc_bones.size():
		if _acc_to_target[b] >= 0:
			order.append(b)
	order.sort_custom(func(a, b): return _bone_depth(_acc_to_target[a]) < _bone_depth(_acc_to_target[b]))
	for b in order:
		var target: int = _acc_to_target[b]
		# ACCADは-Z向き・左-X、Rocketbox骨格は+Z向き・左+Xで、
		# 両者はY軸180度回転の関係にある。回転を骨格空間へ移すには
		# Y軸180度回転で共役する（x・z成分の符号反転）。鏡映
		# （y・z成分の符号反転）にすると回転の向きが反転し、
		# 肘・膝が逆向きに曲がる。
		var g: Quaternion = acc_global[b]
		var mirrored: Quaternion = Quaternion(-g.x, g.y, -g.z, g.w).normalized()
		target_global[target] = (mirrored * _rest_global_quats[target]).normalized()
	for b in order:
		var target: int = _acc_to_target[b]
		var parent := _skeleton.get_bone_parent(target)
		if parent < 0:
			quats[target] = target_global[target]
		else:
			# 親が未対応骨（顔・指の親など）の場合は静止全体回転を使う
			var parent_global: Quaternion = target_global[parent]
			quats[target] = (parent_global.inverse() * target_global[target]).normalized()
	# 頭ピッチ補正（任意の体専用調整、既定0）
	var head := _skeleton.find_bone("Head")
	if head >= 0:
		quats[head] = (quats[head] * Quaternion(Vector3.RIGHT,
				deg_to_rad(head_pitch_deg))).normalized()
	# 骨盤位置: 左右・前後は0.5倍、上下は中心まわり1.25倍（体専用調整）
	# Hips骨の静止位置は原点で、骨盤の高さはアニメーション側が持つ。
	# 中心高さは待機時の足首高さがANKLE_HEIGHTに合うよう較正した。
	var hips := Vector3(
		-hips_rel.x * 0.5,
		1.01 + (hips_rel.y - 0.993) * 1.25,
		-hips_rel.z * 0.5)
	return [quats, hips]


func _bone_depth(bone: int) -> int:
	var depth := 0
	var parent := _skeleton.get_bone_parent(bone)
	while parent >= 0:
		depth += 1
		parent = _skeleton.get_bone_parent(parent)
	return depth


func _sample_action_pose(name: String, time: float) -> Array:
	var entry: Dictionary = _action_clips[name]
	var anim: Animation = entry["anim"]
	var length: float = entry["length"]
	var t := time
	if entry["loop"] and length > 0.0:
		t = fmod(time, length)
	else:
		t = clampf(time, 0.0, length)
	var quats := _rest_quats.duplicate()
	var hips: Vector3 = _rest_pos[_hips_bone]
	for track_info in entry["tracks"]:
		var track: int = track_info["track"]
		var bone: int = track_info["bone"]
		match int(track_info["type"]):
			Animation.TYPE_ROTATION_3D:
				quats[bone] = anim.rotation_track_interpolate(track, t).normalized()
			Animation.TYPE_POSITION_3D:
				if bone == _hips_bone:
					hips = anim.position_track_interpolate(track, t)
	return [quats, hips]


func _blend_poses(a: Array, b: Array, weight_b: float) -> Array:
	var quats: Array = []
	for i in _bone_count:
		quats.append(a[0][i].slerp(b[0][i], weight_b).normalized())
	return [quats, a[1].lerp(b[1], weight_b)]


func _sample_state_pose() -> Array:
	# 速度ブレンド（状態機械対照）。位相は各クリップ時間を進める。
	var speed := Vector2(_state_vel.x, _state_vel.z).length()
	if posture == "crouch":
		var w := clampf(speed / CROUCH_SPEED, 0.0, 1.0)
		return _blend_poses(
			_sample_action_pose("crouch_idle", _state_clip_times["crouch_idle"]),
			_sample_action_pose("crouch_walk", _state_clip_times["crouch_walk"]), w)
	if posture == "carry":
		return _sample_action_pose("walk_carry", _state_clip_times["walk_carry"])
	if posture == "push":
		return _sample_action_pose("push", _state_clip_times["push"])
	var idle := _sample_action_pose("idle_subtle", _state_clip_times["idle_subtle"])
	if speed <= WALK_SPEED:
		var walk := _sample_action_pose("walk_female", _state_clip_times["walk_female"])
		return _blend_poses(idle, walk, clampf(speed / WALK_SPEED, 0.0, 1.0))
	var walk2 := _sample_action_pose("walk_female", _state_clip_times["walk_female"])
	var run := _sample_action_pose("run_female", _state_clip_times["run_female"])
	var w2 := clampf((speed - WALK_SPEED) / (2.74 - WALK_SPEED), 0.0, 1.0)
	return _blend_poses(walk2, run, w2)


func _current_pose_sample() -> Array:
	if _action_name != "":
		return _sample_action_pose(_action_name, _action_time)
	if posture in ["crouch", "carry", "push"] or mode == "state":
		return _sample_state_pose()
	return _sample_mm_pose(_clip_index, _frame)


func _capture_offset(sample: Array) -> void:
	if not _has_display:
		_offset_quats.clear()
		_offset_hips = Vector3.ZERO
		return
	_offset_quats.clear()
	for i in _bone_count:
		_offset_quats.append((_display_quats[i] * sample[0][i].inverse()).normalized())
	_offset_hips = _display_hips - sample[1]


func _capture_offset_for_action(name: String) -> void:
	_capture_offset(_sample_action_pose(name, 0.0))
	_record_transition(name)


func _capture_offset_for_mm() -> void:
	_capture_offset(_sample_mm_pose(_clip_index, _frame))
	_record_transition("mm")


func _record_transition(kind: String) -> void:
	# 受け渡しフレームの不連続は次フレームの実測で記録する。
	# ここでは種類だけ控え、update_characterが跳びを測る。
	transition_events.append({"kind": kind, "time": _time,
			"root_jump": -1.0, "yaw_jump_deg": -1.0})
	_measure_transition = true


func _apply_pose(dt: float) -> void:
	var sample := _current_pose_sample()
	var quats: Array = sample[0]
	var hips: Vector3 = sample[1]
	if _offset_quats.size() == _bone_count:
		var decay := exp(-dt / inertial_tau) if dt > 0.0 else 1.0
		for i in _bone_count:
			_offset_quats[i] = _offset_quats[i].slerp(Quaternion.IDENTITY, 1.0 - decay).normalized()
			quats[i] = (_offset_quats[i] * quats[i]).normalized()
		_offset_hips *= decay
		hips += _offset_hips
	_display_quats = quats
	_display_hips = hips
	_has_display = true
	for i in _bone_count:
		_skeleton.set_bone_pose_rotation(i, quats[i])
	_skeleton.set_bone_pose_position(_hips_bone, hips)
	_apply_ccd_ik()
	_skeleton.force_update_all_bone_transforms()
	_update_fk()


func _update_fk() -> void:
	var left_foot := _skeleton.find_bone("LeftFoot")
	var right_foot := _skeleton.find_bone("RightFoot")
	var left_hand := _skeleton.find_bone("LeftHand")
	var right_hand := _skeleton.find_bone("RightHand")
	var head := _skeleton.find_bone("Head")
	ankle_left = _bone_world(left_foot)
	ankle_right = _bone_world(right_foot)
	wrist_left = _bone_world(left_hand)
	wrist_right = _bone_world(right_hand)
	head_position = _bone_world(head)
	pelvis_position = _bone_world(_hips_bone)
	_fk_valid = true


func _bone_world(bone: int) -> Vector3:
	if bone < 0:
		return position
	var pose := _skeleton.get_bone_global_pose(bone)
	return _skeleton.global_transform * pose.origin


func _update_ik_targets() -> void:
	var forward := Vector3(-sin(facing_yaw), 0, -cos(facing_yaw))
	var right := Vector3(cos(facing_yaw), 0, -sin(facing_yaw))
	var feet := [ankle_left, ankle_right]
	# 足IK: 接地足の高さ合わせ＋部分的な水平固定。着座・遷移中は切る。
	var foot_active := foot_ik_enabled and _transition == "" \
			and posture in ["stand", "crouch", "carry"]
	for i in 2:
		var grounded: bool = feet[i].y <= position.y + ANKLE_HEIGHT + 0.04
		if foot_active and grounded:
			if not _foot_lock_active[i]:
				_foot_lock_pos[i] = feet[i]
				_foot_lock_active[i] = true
			var target: Vector3 = _foot_lock_pos[i]
			target.y = position.y + ANKLE_HEIGHT
			# 固定が古くなりすぎたら現在位置へ寄せる
			if Vector2(target.x - feet[i].x, target.z - feet[i].z).length() > 0.12:
				_foot_lock_pos[i] = feet[i]
				target = feet[i]
				target.y = position.y + ANKLE_HEIGHT
			_foot_targets[i].global_position = target
			_foot_ik[i].influence = 0.5
		else:
			_foot_lock_active[i] = false
			_foot_ik[i].influence = 0.0
		_foot_poles[i].global_position = position + forward * 0.6 \
				+ right * (0.15 if i == 0 else -0.15) + Vector3(0, 0.5, 0)
	# 手IK: 押すときだけ握り位置へ合わせる。
	var hand_active := hand_ik_enabled and posture == "push" and _transition == ""
	for i in 2:
		if hand_active:
			var side := -0.22 if i == 0 else 0.22
			var crate_forward := Vector3(-sin(push_crate_yaw), 0, -cos(push_crate_yaw))
			var crate_right := Vector3(cos(push_crate_yaw), 0, -sin(push_crate_yaw))
			_hand_targets[i].global_position = push_crate_pos \
					- crate_forward * 0.30 + crate_right * side + Vector3(0, 0.45, 0)
			_hand_ik[i].influence = 0.85
		else:
			_hand_ik[i].influence = 0.0
		_hand_poles[i].global_position = position - forward * 0.4 \
				+ right * (0.4 if i == 0 else -0.4) + Vector3(0, 0.6, 0)



func _fk_local() -> Array:
	var pos: Array = []
	var quat: Array = []
	pos.resize(_bone_count)
	quat.resize(_bone_count)
	for i in _bone_count:
		var parent := _skeleton.get_bone_parent(i)
		if parent < 0:
			pos[i] = _display_hips if i == _hips_bone else _rest_pos[i]
			quat[i] = _display_quats[i]
		else:
			pos[i] = pos[parent] + quat[parent] * _rest_pos[i]
			quat[i] = (quat[parent] * _display_quats[i]).normalized()
	return [pos, quat]


func _world_to_local(world: Vector3) -> Vector3:
	# 体が180度回っているため、骨格空間ではx・zを反転する
	var basis := Basis(Vector3.UP, facing_yaw)
	var local: Vector3 = basis.inverse() * (world - position) - Vector3(0, VISUAL_Y, 0)
	return Vector3(-local.x, local.y, -local.z)


func _ccd(chain: Array, target_local: Vector3, strength: float, iterations := 4) -> void:
	# 2骨CCD。chainは[root, middle, end]の骨index。
	for iteration in iterations:
		var fk: Array = _fk_local()
		var pos: Array = fk[0]
		var quat: Array = fk[1]
		var end_pos: Vector3 = pos[chain[2]]
		if end_pos.distance_to(target_local) < 0.005:
			break
		for joint_index in [chain[1], chain[0]]:
			fk = _fk_local()
			pos = fk[0]
			quat = fk[1]
			var joint_pos: Vector3 = pos[joint_index]
			var to_end: Vector3 = (pos[chain[2]] - joint_pos)
			var to_target: Vector3 = (target_local - joint_pos)
			if to_end.length() < 0.001 or to_target.length() < 0.001:
				continue
			var axis: Vector3 = to_end.normalized().cross(to_target.normalized())
			if axis.length() < 0.0001:
				continue
			var angle: float = to_end.normalized().angle_to(to_target.normalized()) * strength
			angle = clampf(angle, -0.6, 0.6)
			var delta: Quaternion = Quaternion(axis.normalized(), angle)
			var parent := _skeleton.get_bone_parent(joint_index)
			var parent_global: Quaternion = quat[parent] if parent >= 0 else Quaternion.IDENTITY
			var new_global: Quaternion = (delta * quat[joint_index]).normalized()
			_display_quats[joint_index] = (parent_global.inverse() * new_global).normalized()
			_skeleton.set_bone_pose_rotation(joint_index, _display_quats[joint_index])


func _apply_ccd_ik() -> void:
	# 足IK: 接地足の高さ合わせ＋部分的な水平固定。着座・遷移中は切る。
	# 手IK: 押すときだけ握り位置へ合わせる。
	# 入力再生は手動ループのため、SkeletonModifierの物理コールバックに
	# 頼らず、ここで解析的に解く。
	var feet := [ankle_left, ankle_right]
	var foot_active := foot_ik_enabled and _transition == "" \
			and posture in ["stand", "crouch", "carry"]
	var leg_chains := [[_skeleton.find_bone("LeftUpperLeg"),
			_skeleton.find_bone("LeftLowerLeg"), _skeleton.find_bone("LeftFoot")],
			[_skeleton.find_bone("RightUpperLeg"),
			_skeleton.find_bone("RightLowerLeg"), _skeleton.find_bone("RightFoot")]]
	for i in 2:
		var grounded: bool = feet[i].y <= position.y + ANKLE_HEIGHT + 0.04
		if foot_active and grounded and _fk_valid:
			if not _foot_lock_active[i]:
				_foot_lock_pos[i] = feet[i]
				_foot_lock_active[i] = true
			var target: Vector3 = _foot_lock_pos[i]
			target.y = position.y + ANKLE_HEIGHT
			if Vector2(target.x - feet[i].x, target.z - feet[i].z).length() > 0.12:
				_foot_lock_pos[i] = feet[i]
				target = feet[i]
				target.y = position.y + ANKLE_HEIGHT
			_ccd(leg_chains[i], _world_to_local(target), 0.4)
		else:
			_foot_lock_active[i] = false
	var hand_active := hand_ik_enabled and posture == "push" and _transition == ""
	if hand_active:
		var arm_chains := [[_skeleton.find_bone("LeftUpperArm"),
				_skeleton.find_bone("LeftLowerArm"), _skeleton.find_bone("LeftHand")],
				[_skeleton.find_bone("RightUpperArm"),
				_skeleton.find_bone("RightLowerArm"), _skeleton.find_bone("RightHand")]]
		for i in 2:
			var side := -0.22 if i == 0 else 0.22
			var crate_forward := Vector3(-sin(push_crate_yaw), 0, -cos(push_crate_yaw))
			var crate_right := Vector3(cos(push_crate_yaw), 0, -sin(push_crate_yaw))
			var target := push_crate_pos - crate_forward * 0.30 \
					+ crate_right * side + Vector3(0, 0.45, 0)
			_ccd(arm_chains[i], _world_to_local(target), 1.0, 16)
			if i == 0:
				debug_hand_target = target
				var fk: Array = _fk_local()
				debug_hand_fk = fk[0][arm_chains[i][2]]
				debug_skel_transform = _skeleton.global_transform

# --- MM検索（godot-motion-matchingと同じ特徴量と重み） ---

func _frame_value(clip_index: int, frame: int, offset: int) -> float:
	var clip: Dictionary = _clips[clip_index]
	return _data[(int(clip["start_frame"]) + frame) * _stride + offset]


func _root_pos_at(clip_index: int, frame_f: float) -> Vector2:
	var clip: Dictionary = _clips[clip_index]
	var count := int(clip["frame_count"])
	var f0 := clampi(int(floor(frame_f)), 0, count - 1)
	var f1 := mini(f0 + 1, count - 1)
	var t := clampf(frame_f - floor(frame_f), 0.0, 1.0)
	var p0 := Vector2(_frame_value(clip_index, f0, 91), _frame_value(clip_index, f0, 92))
	var p1 := Vector2(_frame_value(clip_index, f1, 91), _frame_value(clip_index, f1, 92))
	return p0.lerp(p1, t)


func _root_yaw_at(clip_index: int, frame_f: float) -> float:
	var clip: Dictionary = _clips[clip_index]
	var count := int(clip["frame_count"])
	var f0 := clampi(int(floor(frame_f)), 0, count - 1)
	var f1 := mini(f0 + 1, count - 1)
	var t := clampf(frame_f - floor(frame_f), 0.0, 1.0)
	return lerpf(_frame_value(clip_index, f0, 93), _frame_value(clip_index, f1, 93), t)


func _feature_for_frame(clip_index: int, frame: int) -> Array:
	var clip: Dictionary = _clips[clip_index]
	var count := int(clip["frame_count"])
	var root_pos := Vector2(_frame_value(clip_index, frame, 91), _frame_value(clip_index, frame, 92))
	var root_yaw := _frame_value(clip_index, frame, 93)
	var future: Array = []
	for horizon in FUTURE_HORIZONS:
		var future_frame := mini(frame + int(round(horizon * FRAME_RATE)), count - 1)
		var fp := Vector2(
			_frame_value(clip_index, future_frame, 91),
			_frame_value(clip_index, future_frame, 92))
		var diff := fp - root_pos
		var c := cos(-root_yaw)
		var s := sin(-root_yaw)
		var future_yaw := _frame_value(clip_index, future_frame, 93)
		future.append(Vector3(c * diff.x + s * diff.y, -s * diff.x + c * diff.y,
			wrapf(future_yaw - root_yaw, -PI, PI)))
	var root_vel := Vector2(_frame_value(clip_index, frame, 94), _frame_value(clip_index, frame, 95))
	var ang_vel := _frame_value(clip_index, frame, 96)
	var foot_l := Vector3(
		_frame_value(clip_index, frame, 97), _frame_value(clip_index, frame, 98),
		_frame_value(clip_index, frame, 99))
	var foot_r := Vector3(
		_frame_value(clip_index, frame, 100), _frame_value(clip_index, frame, 101),
		_frame_value(clip_index, frame, 102))
	var foot_l_vel := Vector3(
		_frame_value(clip_index, frame, 103), _frame_value(clip_index, frame, 104),
		_frame_value(clip_index, frame, 105))
	var foot_r_vel := Vector3(
		_frame_value(clip_index, frame, 106), _frame_value(clip_index, frame, 107),
		_frame_value(clip_index, frame, 108))
	return _pack_feature(root_vel, ang_vel, foot_l, foot_r, foot_l_vel, foot_r_vel, future)


func _pack_feature(root_vel: Vector2, ang_vel: float, foot_l: Vector3, foot_r: Vector3,
		foot_l_vel: Vector3, foot_r_vel: Vector3, future: Array) -> Array:
	var rw := sqrt(root_weight)
	var fpw := sqrt(foot_pos_weight) / 0.3
	var fvw := sqrt(foot_vel_weight) / 1.5
	var tw := sqrt(traj_weight) / 0.5
	return [
		Vector3(root_vel.x * rw, root_vel.y * rw, ang_vel * 0.5 * rw),
		foot_l * fpw,
		foot_r * fpw,
		Vector3(foot_l_vel.x, foot_l_vel.z, foot_r_vel.x) * fvw,
		Vector3(foot_r_vel.z * fvw, future[0].x * tw, future[0].y * tw),
		Vector3(future[1].x * tw, future[1].y * tw, future[2].x * tw),
		Vector3(future[2].y * tw, 0.0, 0.0),
		Vector3(sin(future[1].z), cos(future[1].z), sin(future[2].z)) * sqrt(traj_weight) * 0.7,
		Vector3(cos(future[2].z), 0.0, 0.0) * sqrt(traj_weight) * 0.7,
	]


func _build_candidates() -> void:
	_cand_clip.clear()
	_cand_frame.clear()
	_cand_features.clear()
	for clip_index in _clips.size():
		var clip: Dictionary = _clips[clip_index]
		var count := int(clip["frame_count"])
		var last_candidate := count - 16
		var frame := 0
		while frame <= last_candidate:
			_cand_clip.append(clip_index)
			_cand_frame.append(frame)
			for group in _feature_for_frame(clip_index, frame):
				_cand_features.append(group)
			frame += CANDIDATE_STRIDE


func candidate_count() -> int:
	return _cand_clip.size()


func _desired_feature() -> Array:
	var current := _feature_for_frame(_clip_index, clampi(int(round(_frame)), 0,
		int(_clips[_clip_index]["frame_count"]) - 1))
	var target_vel := desired_velocity
	var target_facing := desired_facing_yaw if has_desired_facing else facing_yaw
	if not has_desired_facing and target_vel.length() > 0.1:
		target_facing = atan2(-target_vel.x, -target_vel.z)
	var sim_vel := Vector2(target_vel.x, target_vel.z)
	var sim_facing := facing_yaw
	var sim_pos := Vector2.ZERO
	var future: Array = []
	var elapsed := 0.0
	for horizon in FUTURE_HORIZONS:
		var step: float = horizon - elapsed
		elapsed = horizon
		sim_pos += sim_vel * step
		var diff := wrapf(target_facing - sim_facing, -PI, PI)
		var max_turn: float = deg_to_rad(270.0) * step
		sim_facing += clampf(diff, -max_turn, max_turn)
		var c := cos(-facing_yaw)
		var s := sin(-facing_yaw)
		future.append(Vector3(c * sim_pos.x + s * sim_pos.y, -s * sim_pos.x + c * sim_pos.y,
			wrapf(sim_facing - facing_yaw, -PI, PI)))
	var c := cos(-facing_yaw)
	var s := sin(-facing_yaw)
	var local_vel := Vector2(c * target_vel.x + s * target_vel.z, -s * target_vel.x + c * target_vel.z)
	var foot_l: Vector3 = current[1] / (sqrt(foot_pos_weight) / 0.3)
	var foot_r: Vector3 = current[2] / (sqrt(foot_pos_weight) / 0.3)
	var fvw := sqrt(foot_vel_weight) / 1.5
	var foot_l_vel := Vector3(current[3].x / fvw, 0.0, current[3].y / fvw)
	var foot_r_vel := Vector3(current[3].z / fvw, 0.0, current[4].x / fvw)
	var desired_ang_vel := clampf(wrapf(target_facing - facing_yaw, -PI, PI) * 2.0, -3.0, 3.0)
	return _pack_feature(local_vel, desired_ang_vel, foot_l, foot_r, foot_l_vel, foot_r_vel, future)


func _search_chunk(args: Array) -> void:
	var start: int = args[0]
	var end: int = args[1]
	var chunk: int = args[2]
	var best := 1e30
	var best_index := start
	var d: Array = _desired_features
	for cand in range(start, end):
		var base := cand * FEATURE_GROUPS
		var cost := 0.0
		for g in FEATURE_GROUPS:
			cost += _cand_features[base + g].distance_squared_to(d[g])
		if cost < best:
			best = cost
			best_index = cand
	_chunk_costs[chunk] = best
	_chunk_indices[chunk] = best_index


func _run_search() -> void:
	var t0 := Time.get_ticks_usec()
	_desired_features = _desired_feature()
	var total := _cand_clip.size()
	var threads := clampi(search_threads, 1, 16)
	_chunk_costs.resize(threads)
	_chunk_indices.resize(threads)
	if threads == 1:
		_search_chunk([0, total, 0])
	else:
		var task_ids: Array = []
		var per := total / threads
		for t in threads:
			var start := t * per
			var end := total if t == threads - 1 else (t + 1) * per
			task_ids.append(WorkerThreadPool.add_task(
				Callable(self, "_search_chunk").bind([start, end, t])))
		for id in task_ids:
			WorkerThreadPool.wait_for_task_completion(id)
	var best_cost := 1e30
	var best_cand := 0
	for t in threads:
		if _chunk_costs[t] < best_cost:
			best_cost = _chunk_costs[t]
			best_cand = _chunk_indices[t]
	var continue_cost := _candidate_cost(_clip_index, int(round(_frame)))
	if continue_cost - continuation_bonus <= best_cost:
		_record_search(t0)
		return
	var new_clip := _cand_clip[best_cand]
	var new_frame := float(_cand_frame[best_cand])
	var is_switch: bool = new_clip != _clip_index or abs(new_frame - _frame) > 3.0
	_record_search(t0)
	if is_switch:
		_register_switch(new_clip, new_frame)
		_start_clip(new_clip, new_frame, true)
	else:
		_frame = new_frame
		_prev_root_pos = _root_pos_at(_clip_index, _frame)
		_prev_root_yaw = _root_yaw_at(_clip_index, _frame)
		_yaw_offset = facing_yaw - _prev_root_yaw


func _candidate_cost(clip_index: int, frame: int) -> float:
	var clip: Dictionary = _clips[clip_index]
	var count := int(clip["frame_count"])
	if frame < 0 or frame > count - 2:
		return 1e30
	var feature := _feature_for_frame(clip_index, frame)
	var cost := 0.0
	for g in FEATURE_GROUPS:
		cost += feature[g].distance_squared_to(_desired_features[g])
	return cost


func _record_search(t0: int) -> void:
	var elapsed := Time.get_ticks_usec() - t0
	search_count += 1
	search_total_usec += elapsed
	search_max_usec = maxi(search_max_usec, elapsed)


func _register_switch(new_clip: int, new_frame: float) -> void:
	_dwell_times.append(_time - _last_switch_time)
	_last_switch_time = _time
	switch_events.append({"time": _time, "clip": _clips[new_clip]["name"],
			"frame": new_frame})


func _start_clip(clip_index: int, frame: float, capture_offset: bool) -> void:
	if capture_offset and _has_display:
		_capture_offset(_sample_mm_pose(clip_index, frame))
		var new_yaw_offset := facing_yaw - _root_yaw_at(clip_index, frame)
		var frame_i := clampi(int(round(frame)), 0,
				int(_clips[clip_index]["frame_count"]) - 1)
		var local_vel := Vector2(_frame_value(clip_index, frame_i, 94),
				_frame_value(clip_index, frame_i, 95))
		var c := cos(new_yaw_offset)
		var sn := sin(new_yaw_offset)
		var new_world_vel := Vector3(c * local_vel.x + sn * local_vel.y, 0.0,
				-sn * local_vel.x + c * local_vel.y)
		_root_vel_offset = velocity - new_world_vel
		if _root_vel_offset.length() > 2.0:
			_root_vel_offset = _root_vel_offset.normalized() * 2.0
	else:
		_offset_quats.clear()
		_offset_hips = Vector3.ZERO
		_root_vel_offset = Vector3.ZERO
	_clip_index = clip_index
	_frame = frame
	_prev_root_pos = _root_pos_at(clip_index, frame)
	_prev_root_yaw = _root_yaw_at(clip_index, frame)
	_yaw_offset = facing_yaw - _prev_root_yaw


func _advance_mm(dt: float) -> bool:
	var clip: Dictionary = _clips[_clip_index]
	var count := int(clip["frame_count"])
	var end_frame := float(count - 1)
	_frame += dt * FRAME_RATE
	var ended := false
	if _frame >= end_frame:
		_frame = end_frame
		ended = true
	var root_pos := _root_pos_at(_clip_index, _frame)
	var root_yaw := _root_yaw_at(_clip_index, _frame)
	var delta_clip := root_pos - _prev_root_pos
	var c := cos(_yaw_offset)
	var s := sin(_yaw_offset)
	var delta_world := Vector3(c * delta_clip.x + s * delta_clip.y, 0.0,
		-s * delta_clip.x + c * delta_clip.y)
	var prev_pos := position
	var prev_yaw := facing_yaw
	if root_inertial_tau > 0.0:
		delta_world += _root_vel_offset * dt
		_root_vel_offset *= exp(-dt / root_inertial_tau)
	position += delta_world
	facing_yaw = wrapf(root_yaw + _yaw_offset, -PI, PI)
	rotation.y = facing_yaw
	if dt > 0.0:
		velocity = (position - prev_pos) / dt
		yaw_rate = wrapf(facing_yaw - prev_yaw, -PI, PI) / dt
	_prev_root_pos = root_pos
	_prev_root_yaw = root_yaw
	return ended


# --- 速度制御の移動（状態機械対照と、しゃがみ・運搬・押す） ---

func _advance_velocity(dt: float, speed_cap: float, fixed_heading: bool) -> void:
	var target := desired_velocity
	if target.length() > speed_cap:
		target = target.normalized() * speed_cap
	var accel := ACCELERATION if target.length() > _state_vel.length() else DECELERATION
	_state_vel = _state_vel.move_toward(target, accel * dt)
	var prev_pos := position
	var prev_yaw := facing_yaw
	position += _state_vel * dt
	push_delta = Vector3.ZERO
	if posture == "push":
		push_delta = _state_vel * dt
		push_crate_pos += push_delta
	if not fixed_heading and _state_vel.length() > 0.05:
		var target_yaw := atan2(-_state_vel.x, -_state_vel.z)
		if has_desired_facing:
			target_yaw = desired_facing_yaw
		var diff := wrapf(target_yaw - facing_yaw, -PI, PI)
		facing_yaw = wrapf(facing_yaw + clampf(diff, -TURN_RATE * dt, TURN_RATE * dt), -PI, PI)
	elif has_desired_facing:
		var diff2 := wrapf(desired_facing_yaw - facing_yaw, -PI, PI)
		facing_yaw = wrapf(facing_yaw + clampf(diff2, -TURN_RATE * dt, TURN_RATE * dt), -PI, PI)
	rotation.y = facing_yaw
	if dt > 0.0:
		velocity = (position - prev_pos) / dt
		yaw_rate = wrapf(facing_yaw - prev_yaw, -PI, PI) / dt
	# クリップ位相を進める。移動クリップは速度比で早回し・遅回しする。
	var speed := Vector2(_state_vel.x, _state_vel.z).length()
	_state_clip_times["idle_subtle"] += dt
	_state_clip_times["walk_female"] += dt * clampf(speed / 0.98, 0.2, 1.6)
	_state_clip_times["run_female"] += dt * clampf(speed / 2.74, 0.2, 1.6)
	_state_clip_times["crouch_idle"] += dt
	_state_clip_times["crouch_walk"] += dt * clampf(speed / CROUCH_SPEED, 0.2, 1.4)
	_state_clip_times["walk_carry"] += dt * clampf(speed / CARRY_SPEED, 0.05, 1.2)
	_state_clip_times["push"] += dt * clampf(speed / PUSH_SPEED, 0.05, 1.2)


func _advance_action(dt: float) -> void:
	_action_time += dt
	var entry: Dictionary = _action_clips[_action_name]
	var length: float = entry["length"]
	if _transition in ["sit_enter", "sit_exit"]:
		var t := clampf(_action_time / length, 0.0, 1.0)
		var smooth := t * t * (3.0 - 2.0 * t)
		if _transition == "sit_enter":
			position = _anchor_from_pos.lerp(_anchor_pos, smooth)
			facing_yaw = _anchor_from_yaw + wrapf(_anchor_yaw - _anchor_from_yaw, -PI, PI) * smooth
		rotation.y = facing_yaw
		velocity = Vector3.ZERO
	if _action_time >= length and not _action_loop:
		match _transition:
			"sit_enter":
				_transition = ""
				posture = "seated"
				_action_name = "sitting_talking"
				_action_time = 0.0
				_action_loop = true
				action_log.append({"kind": "sit", "result": "seated", "time": _time})
			"sit_exit":
				_transition = ""
				posture = "stand"
				_end_action("stand_up")
			"pickup":
				_transition = ""
				posture = "carry"
				_action_name = ""
				_carry_box.visible = true
				_capture_offset(_sample_state_pose())
				action_log.append({"kind": "carry_on", "result": "carrying", "time": _time})
			"drop":
				_transition = ""
				posture = "stand"
				_carry_box.visible = false
				_end_action("carry_off")
			_:
				_action_name = ""


func update_character(dt: float) -> void:
	_time += dt
	physics_frames += 1
	if not _pending.is_empty():
		_pending_age += dt
		_try_pending()
	var prev_display_quats := _display_quats.duplicate()
	var prev_pos := position
	var prev_yaw := facing_yaw
	var prev_vel := velocity
	var switches_before := switch_events.size()
	var transitions_before := transition_events.size()
	push_delta = Vector3.ZERO
	if _action_name != "":
		_advance_action(dt)
	elif posture == "seated":
		# 着座待機はアクションとして再生し続ける
		_action_name = "sitting_talking"
		_action_loop = true
		_advance_action(dt)
	elif posture == "crouch":
		_advance_velocity(dt, CROUCH_SPEED, has_desired_facing)
	elif posture == "carry":
		_advance_velocity(dt, CARRY_SPEED, has_desired_facing)
	elif posture == "push":
		_advance_velocity(dt, PUSH_SPEED, true)
	elif mode == "state":
		_advance_velocity(dt, RUN_SPEED, has_desired_facing)
	else:
		_search_timer += 1
		var clip: Dictionary = _clips[_clip_index]
		var at_end := _frame >= float(int(clip["frame_count"]) - 2)
		if _search_timer >= SEARCH_INTERVAL_FRAMES or at_end:
			_search_timer = 0
			_run_search()
		if _advance_mm(dt):
			_search_timer = SEARCH_INTERVAL_FRAMES
	_apply_pose(dt)
	# 跳びの計測
	if prev_display_quats.size() == _bone_count and dt > 0.0:
		var max_angle := 0.0
		for i in _bone_count:
			max_angle = maxf(max_angle, prev_display_quats[i].angle_to(_display_quats[i]))
		var sample: float = max_angle / dt
		var predicted: Vector3 = prev_pos + prev_vel * dt
		var root_jump: float = (position - predicted).length()
		var yaw_jump: float = abs(wrapf(facing_yaw - prev_yaw, -PI, PI))
		if switch_events.size() > switches_before or _measure_transition:
			pose_jump_samples.append(sample)
			root_jump_samples.append(root_jump)
			yaw_jump_samples.append(yaw_jump)
			for i in transition_events.size():
				if float(transition_events[i]["root_jump"]) < 0.0:
					transition_events[i]["root_jump"] = root_jump
					transition_events[i]["yaw_jump_deg"] = rad_to_deg(yaw_jump)
			_measure_transition = false
		else:
			pose_normal_samples.append(sample)
