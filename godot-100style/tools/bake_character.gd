extends SceneTree

const CLIPS := {
 "Idle": ["mocap_idle", "Idle", true],
 "Walk": ["mocap_walk", "Walk", true],
 "Jog": ["mocap_jog", "Jog", true],
 "StartWalkL": ["mocap_startwalkl", "StartWalkL", false],
 "StopWalkL": ["mocap_stopwalkl", "StopWalkL", false],
 "StartJogL": ["mocap_startjogl", "StartJogL", false],
 "StopJogL": ["mocap_stopjogl", "StopJogL", false],
 "Turn90L": ["mocap_turn90l", "Turn90L", false],
 "Turn180L": ["mocap_turn180l", "Turn180L", false],
}

var _final_poses: Array[Transform3D] = []
var _final_globals: Array[Transform3D] = []
var _relaxed_fingers: Dictionary = {}

func _support_geometry(target: Node3D, sk: Skeleton3D) -> Dictionary:
	var mesh: MeshInstance3D = target.find_children("*", "MeshInstance3D", true, false)[0]
	var arrays := mesh.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
	var groups: Dictionary = {}
	for i in vertices.size():
		if vertices[i].y > 0.025:
			continue
		var binding := -1
		var strongest := 0.0
		var vertex := Vector3.ZERO
		for j in 4:
			var bind := bones[i*4+j]
			var bone := sk.find_bone(mesh.skin.get_bind_name(bind))
			vertex += (sk.get_bone_global_rest(bone)*(mesh.skin.get_bind_pose(bind)*vertices[i]))*weights[i*4+j]
			if weights[i*4+j] > strongest:
				strongest = weights[i*4+j]
				binding = bones[i*4+j]
		var name := String(mesh.skin.get_bind_name(binding))
		if not name.ends_with("Foot") and not name.ends_with("Toes"):
			continue
		if not groups.has(name):
			groups[name] = []
		groups[name].append(vertex)
	var result := {"Left": [], "Right": []}
	for name: String in groups:
		var low := Vector3(INF, INF, INF)
		var high := Vector3(-INF, -INF, -INF)
		for v: Vector3 in groups[name]:
			low = low.min(v)
			high = high.max(v)
		var inv := sk.get_bone_global_rest(sk.find_bone(name)).affine_inverse()
		var side := "Left" if name.begins_with("Left") else "Right"
		for x: float in [low.x, high.x]:
			for z: float in [low.z, high.z]:
				result[side].append({"bone": name, "point": vec(inv*Vector3(x, low.y, z))})
	return result

func _sole_height(sk: Skeleton3D, support: Array, poses: Array[Transform3D] = []) -> float:
	var lowest := INF
	for marker: Dictionary in support:
		var bi := sk.find_bone(marker.bone)
		var pose := sk.get_bone_global_pose(bi) if poses.is_empty() else poses[bi]
		lowest = minf(lowest, (pose*unvec(marker.point)).y)
	return lowest

func _hand_pose(sk: Skeleton3D, mocap: bool) -> void:
	if mocap:
		for name: String in _relaxed_fingers:
			sk.set_bone_pose_rotation(sk.find_bone(name), _relaxed_fingers[name])

func _capture_pose(sk: Skeleton3D) -> void:
	_final_poses.clear()
	_final_globals.clear()
	for b in sk.get_bone_count():
		_final_poses.append(sk.get_bone_pose(b))
		_final_globals.append(sk.get_bone_global_pose(b))

func _flat_ik(sk: Skeleton3D, side: String) -> Dictionary:
	var target := Node3D.new()
	target.name = side+"BakeTarget"
	sk.add_child(target)
	var pole := Node3D.new()
	pole.name = side+"BakePole"
	sk.add_child(pole)
	var ik := TwoBoneIK3D.new()
	sk.add_child(ik)
	ik.set_setting_count(1)
	ik.set_root_bone_name(0, side+"UpperLeg")
	ik.set_middle_bone_name(0, side+"LowerLeg")
	ik.set_end_bone_name(0, side+"Foot")
	ik.set_target_node(0, ik.get_path_to(target))
	ik.set_pole_node(0, ik.get_path_to(pole))
	var rotate := CopyTransformModifier3D.new()
	sk.add_child(rotate)
	rotate.set_setting_count(1)
	rotate.set_apply_bone_name(0, side+"Foot")
	rotate.set_reference_type(0, BoneConstraint3D.REFERENCE_TYPE_NODE)
	rotate.set_reference_node(0, rotate.get_path_to(target))
	rotate.set_copy_flags(0, CopyTransformModifier3D.TRANSFORM_FLAG_ROTATION)
	return {"target": target, "pole": pole, "ik": ik, "rotate": rotate}

func _initialize() -> void:
	set_physics_interpolation_enabled(false)
	call_deferred("build")

func build() -> void:
	DirAccess.make_dir_recursive_absolute("res://addons/godot_100style/assets")
	DirAccess.make_dir_recursive_absolute("res://reports")
	var target: Node3D = load("res://source/retargeting/input/body.glb").instantiate()
	target.name = "GrayHumanoid"
	root.add_child(target)
	var sk: Skeleton3D = target.find_children("*", "Skeleton3D", true, false)[0]
	assert(sk.find_bone("Hips") >= 0, "Reimport with BoneMaps first")
	for old_player: Node in target.find_children("*", "AnimationPlayer", true, false):
		old_player.free()
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	target.add_child(player)
	player.owner = target
	var input_lib := AnimationLibrary.new()
	player.add_animation_library("", input_lib)
	var output_lib := AnimationLibrary.new()
	var sources: Dictionary = {}
	for source in ["quaternius", "mocap_idle", "mocap_walk", "mocap_jog", "mocap_startwalkl", "mocap_stopwalkl", "mocap_startjogl", "mocap_stopjogl", "mocap_turn90l", "mocap_turn180l"]:
		var model: Node = load("res://source/retargeting/input/" + source + ".glb").instantiate()
		root.add_child(model)
		sources[source] = model
	var hand_player: AnimationPlayer = sources.quaternius.find_children("*", "AnimationPlayer", true, false)[0]
	hand_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	hand_player.play("Idle")
	hand_player.seek(0.4, true)
	var hand_sk: Skeleton3D = sources.quaternius.find_children("*", "Skeleton3D", true, false)[0]
	for b in hand_sk.get_bone_count():
		var name := hand_sk.get_bone_name(b)
		if "Thumb" in name or "Index" in name or "Middle" in name or "Ring" in name or "Little" in name:
			_relaxed_fingers[name] = hand_sk.get_bone_pose_rotation(b)
	var report: Dictionary = {"fps": 60, "retargeter": "Godot 4.8 scene importer / SkeletonProfileHumanoid",
		"height_m": 1.78, "bone_count": sk.get_bone_count(), "motion_scale": sk.motion_scale, "clips": {}}
	var metadata: Dictionary = {"clips": {}, "feet": {}, "soles": _support_geometry(target, sk)}
	sk.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	sk.skeleton_updated.connect(_capture_pose.bind(sk))
	var floor_ik := {"Left": _flat_ik(sk, "Left"), "Right": _flat_ik(sk, "Right")}
	for side: String in ["Left", "Right"]:
		var bi := sk.find_bone(side + "Foot")
		var toe := sk.find_bone(side + "Toes")
		var rest := sk.get_bone_global_rest(bi)
		var toe_rest := sk.get_bone_global_rest(toe)
		var heel := Vector3(rest.origin.x, 0.012, rest.origin.z - 0.025)
		var tip := Vector3(toe_rest.origin.x, 0.012, toe_rest.origin.z + 0.04)
		metadata.feet[side] = {"heel": vec(rest.affine_inverse() * heel), "toe": vec(toe_rest.affine_inverse() * tip)}
	for alias: String in CLIPS:
		var spec: Array = CLIPS[alias]
		var src_player: AnimationPlayer = sources[spec[0]].find_children("*", "AnimationPlayer", true, false)[0]
		var imported: Animation = src_player.get_animation(String(spec[1]).trim_suffix("_Loop")).duplicate(true)
		imported.loop_mode = Animation.LOOP_NONE
		for track in imported.get_track_count():
			var path := imported.track_get_path(track)
			if path.get_subname_count() == 1:
				imported.track_set_path(track, NodePath(String(target.get_path_to(sk)) + ":" + path.get_subname(0)))
		input_lib.add_animation(alias, imported)
		sk.reset_bone_poses()
		var baked := Animation.new()
		baked.length = imported.length
		baked.step = 1.0/60.0
		baked.loop_mode = Animation.LOOP_LINEAR if spec[2] else Animation.LOOP_NONE
		for b in sk.get_bone_count():
			for type in [Animation.TYPE_POSITION_3D, Animation.TYPE_ROTATION_3D, Animation.TYPE_SCALE_3D]:
				var tr := baked.add_track(type)
				baked.track_set_path(tr, NodePath("Humanoid/GeneralSkeleton:" + sk.get_bone_name(b)))
		var frame_count := roundi(imported.length * 60.0)
		var samples: Array = []
		player.play(alias)
		var minima := {"Left": INF, "Right": INF}
		# Constant per-foot height calibration compensates different limb ratios.
		# Native IK preserves the source knee plane; no gait is synthesized.
		var calibrate := true
		for frame in frame_count+1:
			player.seek(imported.length*float(frame)/frame_count, true)
			for side: String in ["Left", "Right"]:
				minima[side] = minf(minima[side], _sole_height(sk, metadata.soles[side]))
		var body_offset: float = -maxf(minima.Left, minima.Right) + 0.006 if calibrate else 0.0
		for frame in frame_count + 1:
			var t := imported.length * float(frame) / frame_count
			player.seek(t, true)
			_hand_pose(sk, String(spec[0]).begins_with("mocap_"))
			var hips := sk.find_bone("Hips")
			sk.set_bone_pose_position(hips, sk.get_bone_pose_position(hips)+Vector3.UP*body_offset)
			if alias == "Idle":
				sk.set_bone_pose_position(hips,sk.get_bone_pose_position(hips)+Vector3.UP*.005)
				var spine := sk.find_bone("Spine")
				var reference := sk.get_bone_global_pose(spine)
				reference.basis = Basis(Vector3.RIGHT,deg_to_rad(2.5))*reference.basis
				sk.set_bone_global_pose(spine,reference)
			sk.force_update_all_bone_transforms()
			for side: String in ["Left", "Right"]:
				var native: Dictionary = floor_ik[side]
				var foot := sk.get_bone_global_pose(sk.find_bone(side+"Foot"))
				var knee := sk.get_bone_global_pose(sk.find_bone(side+"LowerLeg")).origin
				var hip := sk.get_bone_global_pose(sk.find_bone(side+"UpperLeg")).origin
				var bend := knee-(hip+foot.origin)*0.5
				native.target.transform = foot
				if alias == "Idle":
					# The source stance has both ankles behind the pelvis. Edit one
					# reference pose with the existing native solver at joint heads.
					var toe := sk.get_bone_global_pose(sk.find_bone(side+"Toes"))
					var heel := foot*unvec(metadata.feet[side].heel)
					var tip := toe*unvec(metadata.feet[side].toe)
					var direction := tip-heel
					native.target.basis = Basis(Vector3.RIGHT,atan2(direction.y,direction.z))*foot.basis
					native.target.position.z += .10
					native.target.position.y -= .005
				if calibrate:
					native.target.position.y += maxf(0.0, 0.006-_sole_height(sk, metadata.soles[side]))
				native.pole.position = knee + (bend.normalized()*0.5 if bend.length()>0.01 else Vector3(0, 0, 0.5))
				native.ik.influence = 1.0 if calibrate else 0.0
				native.rotate.influence = 1.0 if calibrate else 0.0
			_final_poses.clear()
			sk.advance(1.0/60)
			# Skeleton updates are deferred. Two process boundaries also cover
			# an unchanged pose, for which Godot deliberately emits no signal.
			await process_frame
			await process_frame
			if _final_poses.is_empty():
				_capture_pose(sk)
			for b in sk.get_bone_count():
				baked.position_track_insert_key(b*3, t, _final_poses[b].origin)
				baked.rotation_track_insert_key(b*3+1, t, _final_poses[b].basis.get_rotation_quaternion())
				baked.scale_track_insert_key(b*3+2, t, _final_poses[b].basis.get_scale())
			var feet: Dictionary = {}
			for side: String in ["Left", "Right"]:
				var heel := _final_globals[sk.find_bone(side+"Foot")] * unvec(metadata.feet[side].heel)
				var toe := _final_globals[sk.find_bone(side+"Toes")] * unvec(metadata.feet[side].toe)
				feet[side] = {"heel": vec(heel), "toe": vec(toe), "height": _sole_height(sk, metadata.soles[side], _final_globals)}
			samples.append(feet)
		output_lib.add_animation(alias, baked)
		metadata.clips[alias] = {"length": baked.length, "loop": spec[2], "source": spec[0], "source_clip": spec[1], "samples": samples}
		if String(spec[0]).begins_with("mocap_") and alias != "Idle":
			var selection: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://source/mocap_selection.json"))[alias]
			var source_sk: Skeleton3D = sources[spec[0]].find_children("*", "Skeleton3D", true, false)[0]
			metadata.clips[alias].ground_speed_m_s = float(selection.measured_speed_m_s)*float(report.motion_scale)/source_sk.motion_scale
		
		report.clips[alias] = {"source": spec[0], "source_clip": spec[1], "length": baked.length,
			"frames": frame_count + 1, "loop": spec[2], "flat_floor_body_offset_m": body_offset,
			"raw_sole_minima_m": minima}
		print("BAKED ", alias, " ", baked.length, " seconds")
	player.stop()
	for native: Dictionary in floor_ik.values():
		for node: Node in native.values():
			node.free()
	player.remove_animation_library("")
	player.add_animation_library("", output_lib)
	sk.motion_scale = 1.0
	sk.reset_bone_poses()
	var doc := GLTFDocument.new()
	doc.root_node_mode = GLTFDocument.ROOT_NODE_MODE_MULTI_ROOT
	var state := GLTFState.new()
	state.bake_fps = 60
	assert(doc.append_from_scene(target, state) == OK)
	assert(doc.write_to_filesystem(state, "res://source/retargeting/retargeted.glb") == OK)
	write_json("res://source/retargeting/retargeted_metadata.json", metadata)
	write_json("res://reports/retargeting.json", report)
	for model: Node in sources.values():
		model.free()
	target.free()
	quit()

func vec(v: Vector3) -> Array:
	return [v.x, v.y, v.z]

func unvec(v: Array) -> Vector3:
	return Vector3(v[0], v[1], v[2])

func write_json(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	assert(file != null)
	file.store_string(JSON.stringify(data, "\t") + "\n")
