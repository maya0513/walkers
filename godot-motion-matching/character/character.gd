extends Node3D
## ACCAD Female1の移動クリップ群に対する、モーションマッチングと
## 状態機械の2つの選択器。姿勢サンプラ、慣性化、カプセル同期は共通で、
## 「次に何を再生するか」の決め方だけが違う。
##
## キャラクターは移動方向と目標速度（と任意で固定する体の向き）だけを受け取る。
## カメラと入力は持たない。位置は仮想root（地面上の点）で、向きはfacing_yaw。

const FRAME_RATE := 30.0
const SEARCH_INTERVAL_FRAMES := 6  # 60fps物理で10Hz
const CANDIDATE_STRIDE := 2
const FUTURE_HORIZONS := [0.17, 0.33, 0.5]
const FEATURE_GROUPS := 9
var inertial_tau := 0.15
var root_inertial_tau := 0.05
const WALK_SPEED := 1.05
const RUN_SPEED := 4.2

# 特徴量の尺度と重み（判定基準は固定し、重み探索は事前に決めた範囲だけ）
var traj_weight := 1.2
var foot_pos_weight := 0.35
var foot_vel_weight := 0.35
var root_weight := 1.0
var continuation_bonus := 1.0
var search_threads := 8

var mode := "mm"  # "mm" または "baseline"
var desired_velocity := Vector3.ZERO
var desired_facing_yaw := 0.0
var has_desired_facing := false
var facing_yaw := 0.0
var velocity := Vector3.ZERO  # root変位から測った実速度
var yaw_rate := 0.0
var ankle_left := Vector3.ZERO
var ankle_right := Vector3.ZERO
var head_position := Vector3.ZERO

# 計測用
var switch_events: Array = []  # {time, clip, frame}
var search_count := 0
var search_total_usec := 0
var search_max_usec := 0
var physics_frames := 0
var pose_jump_samples: Array = []  # 切替フレームの関節角速度残差
var pose_normal_samples: Array = []
var root_jump_samples: Array = []
var yaw_jump_samples: Array = []

var _meta: Dictionary = {}
var _data := PackedFloat32Array()
var _stride := 0
var _bones: Array = []
var _clips: Array = []
var _clip_by_name := {}
var _skeleton: Skeleton3D

var _cand_clip := PackedInt32Array()
var _cand_frame := PackedInt32Array()
var _cand_features := PackedVector3Array()
var _desired_features: Array = []
var _chunk_costs := PackedFloat32Array()
var _chunk_indices := PackedInt32Array()

var _clip_index := 0
var _frame := 0.0
var _playback_speed := 1.0
var _yaw_offset := 0.0
var _prev_root_pos := Vector2.ZERO
var _prev_root_yaw := 0.0
var _prev_velocity := Vector3.ZERO
var _search_timer := 0
var _time := 0.0
var _display_quats: Array = []
var _display_hips := Vector3.ZERO
var _offset_quats: Array = []
var _offset_hips := Vector3.ZERO
var _root_vel_offset := Vector3.ZERO
var _has_display := false
var _last_switch_time := 0.0
var _dwell_times: Array = []

# 状態機械
var _state := "idle"
var _trim_start := 0.0
var _trim_end := 0.0
var _loop_clip := false

const BASELINE_TRIMS := {
	"stand": [0, 90, true],
	"stand_to_walk": [30, 105, false],
	"walk": [15, 215, true],
	"walk_to_stand_2": [30, 140, false],
	"walk_to_run": [90, 155, false],
	"run": [0, 35, true],
	"run_to_walk": [0, 75, false],
	"run_to_stand": [0, 105, false],
	"walk_turn_left_90": [105, 165, false],
	"walk_turn_right_90": [105, 165, false],
	"walk_turn_around_180": [135, 210, false],
	"walk_turn_around_180_mirror": [135, 210, false],
	"run_turn_left_90": [0, 63, false],
	"run_turn_right_90": [90, 150, false],
	"run_turn_around": [30, 105, false],
	"run_turn_around_mirror": [30, 105, false],
	"stand_to_walk_back": [90, 165, false],
	"walk_backwards": [60, 300, true],
	"walk_backwards_to_stand": [60, 210, false],
	"side_step_left": [120, 255, true],
	"side_step_right": [90, 240, true],
}


func setup() -> void:
	var meta_text := FileAccess.get_file_as_string("res://assets/database.json")
	_meta = JSON.parse_string(meta_text)
	_stride = int(_meta["frame_stride"])
	_bones = _meta["bones"]
	_clips = _meta["clips"]
	for i in _clips.size():
		_clip_by_name[_clips[i]["name"]] = i
	var bytes := FileAccess.get_file_as_bytes("res://assets/database.bin")
	_data = bytes.to_float32_array()
	_build_mannequin()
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
	_prev_velocity = Vector3.ZERO
	yaw_rate = 0.0
	_state = "idle"
	_search_timer = 0
	_has_display = false
	_offset_quats.clear()
	_offset_hips = Vector3.ZERO
	_start_clip(_clip_by_name["stand"], 10.0, 1.0, false)
	_apply_pose(0.0)


func set_input(vel: Vector3, facing: float, use_facing: bool) -> void:
	desired_velocity = Vector3(vel.x, 0.0, vel.z)
	desired_facing_yaw = facing
	has_desired_facing = use_facing


func dwell_times() -> Array:
	return _dwell_times


func current_clip_name() -> String:
	return _clips[_clip_index]["name"]


func current_frame() -> float:
	return _frame


func refresh_fk() -> void:
	if _has_display:
		_update_fk()


func _build_mannequin() -> void:
	_skeleton = Skeleton3D.new()
	_skeleton.name = "Skeleton3D"
	add_child(_skeleton)
	for i in _bones.size():
		var bone: Dictionary = _bones[i]
		_skeleton.add_bone(bone["name"])
		if int(bone["parent"]) >= 0:
			_skeleton.set_bone_parent(i, int(bone["parent"]))
		var offset: Array = bone["offset"]
		var rest := Transform3D(Basis.IDENTITY, Vector3(offset[0], offset[1], offset[2]))
		_skeleton.set_bone_rest(i, rest)
		_skeleton.set_bone_pose_position(i, rest.origin)
		_skeleton.set_bone_pose_rotation(i, Quaternion.IDENTITY)
	var segment_target := {
		"Hips": "ToSpine", "ToSpine": "Spine", "Spine": "Spine1",
		"Spine1": "Neck", "Neck": "Head",
		"LeftShoulder": "LeftArm", "LeftArm": "LeftForeArm",
		"LeftForeArm": "LeftHand",
		"RightShoulder": "RightArm", "RightArm": "RightForeArm",
		"RightForeArm": "RightHand",
		"LeftUpLeg": "LeftLeg", "LeftLeg": "LeftFoot", "LeftFoot": "LeftToeBase",
		"RightUpLeg": "RightLeg", "RightLeg": "RightFoot", "RightFoot": "RightToeBase",
	}
	var radii := {
		"Hips": 0.14, "ToSpine": 0.13, "Spine": 0.13, "Spine1": 0.12,
		"Neck": 0.05, "Head": 0.11,
		"LeftShoulder": 0.055, "LeftArm": 0.05, "LeftForeArm": 0.045, "LeftHand": 0.035,
		"RightShoulder": 0.055, "RightArm": 0.05, "RightForeArm": 0.045, "RightHand": 0.035,
		"LeftUpLeg": 0.075, "LeftLeg": 0.055, "LeftFoot": 0.04, "LeftToeBase": 0.03,
		"RightUpLeg": 0.075, "RightLeg": 0.055, "RightFoot": 0.04, "RightToeBase": 0.03,
	}
	var materials := {}
	for key in ["torso", "limb", "head", "foot"]:
		var mat := StandardMaterial3D.new()
		mat.roughness = 0.85
		materials[key] = mat
	materials["torso"].albedo_color = Color(0.16, 0.45, 0.5)
	materials["limb"].albedo_color = Color(0.35, 0.38, 0.42)
	materials["head"].albedo_color = Color(0.72, 0.6, 0.52)
	materials["foot"].albedo_color = Color(0.15, 0.15, 0.17)
	var index_by_name := {}
	for i in _bones.size():
		index_by_name[_bones[i]["name"]] = i
	for i in _bones.size():
		var bone: Dictionary = _bones[i]
		var name: String = bone["name"]
		var target_offset: Vector3
		if segment_target.has(name):
			var child: Dictionary = _bones[index_by_name[segment_target[name]]]
			var o: Array = child["offset"]
			target_offset = Vector3(o[0], o[1], o[2])
		elif bone["end_offset"] != null:
			var o: Array = bone["end_offset"]
			target_offset = Vector3(o[0], o[1], o[2])
		else:
			continue
		var length := target_offset.length()
		if length < 0.01:
			continue
		var radius: float = radii.get(name, 0.05)
		var capsule := CapsuleMesh.new()
		capsule.radius = radius
		capsule.height = length + radius * 1.2
		capsule.radial_segments = 10
		capsule.rings = 4
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.mesh = capsule
		var mat_key := "limb"
		if name in ["Hips", "ToSpine", "Spine", "Spine1"]:
			mat_key = "torso"
		elif name in ["Head", "Neck"]:
			mat_key = "head"
		elif name.contains("Foot") or name.contains("Toe"):
			mat_key = "foot"
		mesh_instance.material_override = materials[mat_key]
		var dir := target_offset.normalized()
		var quat := Quaternion(Vector3.UP, dir) if abs(dir.dot(Vector3.UP)) < 0.999 else Quaternion.IDENTITY
		if dir.dot(Vector3.UP) < -0.999:
			quat = Quaternion(Vector3.RIGHT, PI)
		mesh_instance.transform = Transform3D(Basis(quat), target_offset * 0.5)
		var attachment := BoneAttachment3D.new()
		attachment.bone_name = name
		attachment.add_child(mesh_instance)
		_skeleton.add_child(attachment)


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
	# 現在の姿勢特徴は現在のフレームから、未来軌跡は入力から生成する。
	# 入力の未来は先読みしない。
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
	# 姿勢部分は現在フレームの特徴をそのまま使い、root速度と未来軌跡を差し替える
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
	var d0: Vector3 = _desired_features[0]
	var d1: Vector3 = _desired_features[1]
	var d2: Vector3 = _desired_features[2]
	var d3: Vector3 = _desired_features[3]
	var d4: Vector3 = _desired_features[4]
	var d5: Vector3 = _desired_features[5]
	var d6: Vector3 = _desired_features[6]
	var d7: Vector3 = _desired_features[7]
	var d8: Vector3 = _desired_features[8]
	for cand in range(start, end):
		var base := cand * FEATURE_GROUPS
		var cost := 0.0
		cost += _cand_features[base].distance_squared_to(d0)
		cost += _cand_features[base + 1].distance_squared_to(d1)
		cost += _cand_features[base + 2].distance_squared_to(d2)
		cost += _cand_features[base + 3].distance_squared_to(d3)
		cost += _cand_features[base + 4].distance_squared_to(d4)
		cost += _cand_features[base + 5].distance_squared_to(d5)
		cost += _cand_features[base + 6].distance_squared_to(d6)
		cost += _cand_features[base + 7].distance_squared_to(d7)
		cost += _cand_features[base + 8].distance_squared_to(d8)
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
	# 継続ボーナス: 現在のクリップをそのまま続ける候補を評価し直す
	var expected_frame := _frame
	var best_cost := 1e30
	var best_cand := 0
	for t in threads:
		if _chunk_costs[t] < best_cost:
			best_cost = _chunk_costs[t]
			best_cand = _chunk_indices[t]
	var continue_cost := _candidate_cost(_clip_index, int(round(expected_frame)))
	if continue_cost - continuation_bonus <= best_cost:
		# 継続する。検索だけ行い、切替はしない
		_record_search(t0)
		return
	var new_clip := _cand_clip[best_cand]
	var new_frame := float(_cand_frame[best_cand])
	var is_switch: bool = new_clip != _clip_index or abs(new_frame - expected_frame) > 3.0
	_record_search(t0)
	if is_switch:
		_register_switch(new_clip, new_frame)
		_start_clip(new_clip, new_frame, 1.0, true)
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
	switch_events.append({
		"time": _time,
		"clip": _clips[new_clip]["name"],
		"frame": new_frame,
	})


func _start_clip(clip_index: int, frame: float, speed: float, capture_offset: bool) -> void:
	if capture_offset and _has_display:
		var sample := _sample_pose(clip_index, frame)
		_offset_quats.clear()
		for i in _bones.size():
			_offset_quats.append((_display_quats[i] * sample[0][i].inverse()).normalized())
		_offset_hips = _display_hips - sample[1]
	else:
		_offset_quats.clear()
		_offset_hips = Vector3.ZERO
	if capture_offset and _has_display and root_inertial_tau > 0.0:
		var new_yaw_offset := facing_yaw - _root_yaw_at(clip_index, frame)
		var frame_i := clampi(int(round(frame)), 0, int(_clips[clip_index]["frame_count"]) - 1)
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
		_root_vel_offset = Vector3.ZERO
	_clip_index = clip_index
	_frame = frame
	_playback_speed = speed
	_prev_root_pos = _root_pos_at(clip_index, frame)
	_prev_root_yaw = _root_yaw_at(clip_index, frame)
	_yaw_offset = facing_yaw - _prev_root_yaw


func _sample_pose(clip_index: int, frame_f: float) -> Array:
	var clip: Dictionary = _clips[clip_index]
	var count := int(clip["frame_count"])
	var f0 := clampi(int(floor(frame_f)), 0, count - 1)
	var f1 := mini(f0 + 1, count - 1)
	var t := clampf(frame_f - floor(frame_f), 0.0, 1.0)
	var base0 := (int(clip["start_frame"]) + f0) * _stride
	var base1 := (int(clip["start_frame"]) + f1) * _stride
	var hips := Vector3(
		lerpf(_data[base0], _data[base1], t),
		lerpf(_data[base0 + 1], _data[base1 + 1], t),
		lerpf(_data[base0 + 2], _data[base1 + 2], t))
	var quats: Array = []
	for b in _bones.size():
		var o := 3 + b * 4
		var q0 := Quaternion(_data[base0 + o], _data[base0 + o + 1],
			_data[base0 + o + 2], _data[base0 + o + 3])
		var q1 := Quaternion(_data[base1 + o], _data[base1 + o + 1],
			_data[base1 + o + 2], _data[base1 + o + 3])
		if q0.dot(q1) < 0.0:
			q1 = -q1
		quats.append(q0.slerp(q1, t).normalized())
	return [quats, hips]


func _apply_pose(dt: float) -> void:
	var sample := _sample_pose(_clip_index, _frame)
	var quats: Array = sample[0]
	var hips: Vector3 = sample[1]
	if _offset_quats.size() == _bones.size():
		var decay := exp(-dt / inertial_tau) if dt > 0.0 else 1.0
		for i in _bones.size():
			_offset_quats[i] = _offset_quats[i].slerp(Quaternion.IDENTITY, 1.0 - decay).normalized()
			quats[i] = (_offset_quats[i] * quats[i]).normalized()
		_offset_hips *= decay
		hips += _offset_hips
	_display_quats = quats
	_display_hips = hips
	_has_display = true
	for i in _bones.size():
		_skeleton.set_bone_pose_rotation(i, quats[i])
		if i == 0:
			_skeleton.set_bone_pose_position(i, hips)
	_update_fk()


func _update_fk() -> void:
	var global_pos: Array = []
	var global_quat: Array = []
	for i in _bones.size():
		var bone: Dictionary = _bones[i]
		var parent := int(bone["parent"])
		if parent < 0:
			global_pos.append(_display_hips)
			global_quat.append(_display_quats[i])
		else:
			var o: Array = bone["offset"]
			var offset := Vector3(o[0], o[1], o[2])
			global_pos.append(global_pos[parent] + global_quat[parent] * offset)
			global_quat.append((global_quat[parent] * _display_quats[i]).normalized())
	var yaw_basis := Basis(Vector3.UP, facing_yaw)
	var index_by_name := {}
	for i in _bones.size():
		index_by_name[_bones[i]["name"]] = i
	ankle_left = position + yaw_basis * global_pos[index_by_name["LeftFoot"]]
	ankle_right = position + yaw_basis * global_pos[index_by_name["RightFoot"]]
	head_position = position + yaw_basis * global_pos[index_by_name["Head"]]


func _advance(dt: float) -> bool:
	# クリップを進め、root変位でカプセルを駆動する。末尾に達したらtrue。
	var clip: Dictionary = _clips[_clip_index]
	var count := int(clip["frame_count"])
	var end_frame := _trim_end if mode == "baseline" else float(count - 1)
	_frame += dt * FRAME_RATE * _playback_speed
	var ended := false
	if _frame >= end_frame:
		if mode == "baseline" and _loop_clip:
			_frame = _trim_start + fmod(_frame - _trim_start, maxf(end_frame - _trim_start, 1.0))
			_prev_root_pos = _root_pos_at(_clip_index, _frame)
			_prev_root_yaw = _root_yaw_at(_clip_index, _frame)
			_yaw_offset = facing_yaw - _prev_root_yaw
			_capture_offset_only()
		else:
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


func _capture_offset_only() -> void:
	if not _has_display:
		return
	var sample := _sample_pose(_clip_index, _frame)
	_offset_quats.clear()
	for i in _bones.size():
		_offset_quats.append((_display_quats[i] * sample[0][i].inverse()).normalized())
	_offset_hips = _display_hips - sample[1]


func _baseline_start(name: String, state: String, speed: float = 1.0) -> void:
	var trim: Array = BASELINE_TRIMS[name]
	_trim_start = float(trim[0])
	_trim_end = float(trim[1])
	_loop_clip = bool(trim[2])
	_state = state
	_register_switch(_clip_by_name[name], _trim_start)
	_start_clip(_clip_by_name[name], _trim_start, speed, true)


func _desired_facing() -> float:
	if has_desired_facing:
		return desired_facing_yaw
	if desired_velocity.length() > 0.1:
		return atan2(-desired_velocity.x, -desired_velocity.z)
	return facing_yaw


func _baseline_decide(ended: bool, dt: float) -> void:
	var speed := desired_velocity.length()
	var angle := wrapf(_desired_facing() - facing_yaw, -PI, PI)
	var forward := Vector3(-sin(facing_yaw), 0.0, -cos(facing_yaw))
	var right := Vector3(cos(facing_yaw), 0.0, -sin(facing_yaw))
	var local_vel := Vector2(desired_velocity.dot(right), desired_velocity.dot(forward))
	match _state:
		"idle":
			if speed > 0.1:
				if has_desired_facing and local_vel.y < -0.3 and abs(local_vel.x) < 0.3:
					_baseline_start("stand_to_walk_back", "start_back")
				elif has_desired_facing and abs(local_vel.x) > 0.3 and abs(local_vel.y) < 0.3:
					_baseline_start("side_step_left" if local_vel.x < 0.0 else "side_step_right", "side")
				elif abs(angle) > deg_to_rad(55.0):
					_baseline_turn(angle, false)
				else:
					_baseline_start("stand_to_walk", "start")
		"start":
			if ended:
				if speed > 2.0:
					_baseline_start("walk_to_run", "walk_to_run")
				elif speed > 0.1:
					_baseline_start("walk", "walk", WALK_SPEED / 1.07)
				else:
					_baseline_start("walk_to_stand_2", "stop")
		"start_back":
			if ended:
				_baseline_start("walk_backwards", "backward", 0.85)
		"walk":
			if speed < 0.1:
				_baseline_start("walk_to_stand_2", "stop")
			elif has_desired_facing and local_vel.y < -0.3 and abs(local_vel.x) < 0.3:
				_baseline_start("stand_to_walk_back", "start_back")
			elif has_desired_facing and abs(local_vel.x) > 0.3 and abs(local_vel.y) < 0.3:
				_baseline_start("side_step_left" if local_vel.x < 0.0 else "side_step_right", "side")
			elif speed > 2.0:
				_baseline_start("walk_to_run", "walk_to_run")
			elif abs(angle) > deg_to_rad(55.0):
				_baseline_turn(angle, false)
			else:
				_steer(angle, deg_to_rad(90.0) * dt)
		"walk_to_run":
			if ended:
				_baseline_start("run", "run", RUN_SPEED / 4.59)
		"run":
			if speed < 0.1:
				_baseline_start("run_to_stand", "stop")
			elif speed < 2.0:
				_baseline_start("run_to_walk", "run_to_walk")
			elif abs(angle) > deg_to_rad(55.0):
				_baseline_turn(angle, true)
			else:
				_steer(angle, deg_to_rad(60.0) * dt)
		"run_to_walk":
			if ended:
				_baseline_start("walk", "walk", WALK_SPEED / 1.07)
		"stop":
			if ended:
				_baseline_start("stand", "idle")
		"turn":
			if ended:
				if speed > 2.0:
					_baseline_start("walk_to_run", "walk_to_run")
				elif speed > 0.1:
					_baseline_start("walk", "walk", WALK_SPEED / 1.07)
				else:
					_baseline_start("walk_to_stand_2", "stop")
		"backward":
			if has_desired_facing and abs(local_vel.x) > 0.3 and abs(local_vel.y) < 0.3:
				_baseline_start("side_step_left" if local_vel.x < 0.0 else "side_step_right", "side")
			elif speed < 0.1:
				_baseline_start("walk_backwards_to_stand", "stop")
			elif not has_desired_facing:
				_baseline_start("walk_to_stand_2", "stop")
		"side":
			if speed < 0.1:
				_baseline_start("stand", "idle")
			elif not has_desired_facing:
				_baseline_start("walk", "walk", WALK_SPEED / 1.07)


func _steer(angle: float, max_step: float) -> void:
	_yaw_offset += clampf(angle, -max_step, max_step)


func _baseline_turn(angle: float, running: bool) -> void:
	var degrees := rad_to_deg(abs(angle))
	var name: String
	if running:
		if degrees > 135.0:
			name = "run_turn_around" if angle > 0.0 else "run_turn_around_mirror"
		else:
			name = "run_turn_left_90" if angle > 0.0 else "run_turn_right_90"
	else:
		if degrees > 135.0:
			name = "walk_turn_around_180" if angle > 0.0 else "walk_turn_around_180_mirror"
		else:
			name = "walk_turn_left_90" if angle > 0.0 else "walk_turn_right_90"
	_baseline_start(name, "turn")


func update_character(dt: float) -> void:
	_time += dt
	physics_frames += 1
	var prev_display_quats := _display_quats.duplicate()
	var prev_pos := position
	var prev_yaw := facing_yaw
	var prev_vel := velocity
	var switches_before := switch_events.size()
	if mode == "mm":
		_search_timer += 1
		var clip: Dictionary = _clips[_clip_index]
		var at_end := _frame >= float(int(clip["frame_count"]) - 2)
		if _search_timer >= SEARCH_INTERVAL_FRAMES or at_end:
			_search_timer = 0
			_run_search()
		var ended := _advance(dt)
		if ended:
			_search_timer = SEARCH_INTERVAL_FRAMES
	else:
		var ended := _frame >= _trim_end and not _loop_clip
		_baseline_decide(ended, dt)
		_advance(dt)
	_apply_pose(dt)
	# 跳びの計測: 切替フレームと通常フレームの関節角速度
	if prev_display_quats.size() == _bones.size() and dt > 0.0:
		var max_angle := 0.0
		for i in _bones.size():
			var angle: float = prev_display_quats[i].angle_to(_display_quats[i])
			max_angle = maxf(max_angle, angle)
		var sample := max_angle / dt
		if switch_events.size() > switches_before:
			pose_jump_samples.append(sample)
			var predicted := prev_pos + prev_vel * dt
			root_jump_samples.append((position - predicted).length())
			yaw_jump_samples.append(abs(wrapf(facing_yaw - prev_yaw, -PI, PI)))
		else:
			pose_normal_samples.append(sample)
	_prev_velocity = velocity
