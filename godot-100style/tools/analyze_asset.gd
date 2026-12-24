extends SceneTree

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
			var bone := sk.find_bone(mesh.skin.get_bind_name(bind)) if mesh.skin.get_bind_name(bind) != &"" else mesh.skin.get_bind_bone(bind)
			vertex += (sk.get_bone_global_rest(bone)*(mesh.skin.get_bind_pose(bind)*vertices[i]))*weights[i*4+j]
			if weights[i*4+j] > strongest:
				strongest = weights[i*4+j]
				binding = bones[i*4+j]
		var name := String(mesh.skin.get_bind_name(binding)) if mesh.skin.get_bind_name(binding) != &"" else String(sk.get_bone_name(mesh.skin.get_bind_bone(binding)))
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
				result[side].append({"bone": name, "point": vec(inv*Vector3(x, low.y, z)), "top":vec(inv*Vector3(x,high.y,z))})
	return result

func _sole_height(sk: Skeleton3D, support: Array, poses: Array[Transform3D] = []) -> float:
	var lowest := INF
	for marker: Dictionary in support:
		var bi := sk.find_bone(marker.bone)
		var pose := sk.get_bone_global_pose(bi) if poses.is_empty() else poses[bi]
		lowest = minf(lowest, (pose*unvec(marker.point)).y)
	return lowest

func _initialize() -> void:
	set_physics_interpolation_enabled(false)
	call_deferred("analyze")
func analyze() -> void:
	var source_mode := "source" in OS.get_cmdline_user_args()
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	state.bake_fps = 60
	assert(doc.append_from_file("res://source/retargeting/retargeted.glb" if source_mode else "res://addons/godot_100style/assets/gray_humanoid.glb", state) == OK)
	var model := doc.generate_scene(state,60.0)
	root.add_child(model)
	var sk: Skeleton3D = model.find_children("*", "Skeleton3D", true, false)[0]
	var player: AnimationPlayer = model.find_children("*", "AnimationPlayer", true, false)[0]
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var build: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://source/retargeting/symmetry_build.json"))
	var metadata := {"fps":60, "root_motion":true, "clips":{}, "feet":{}, "soles":_support_geometry(model,sk)}
	for side: String in ["Left","Right"]:
		var foot := sk.get_bone_global_rest(sk.find_bone(side+"Foot"))
		var toe := sk.get_bone_global_rest(sk.find_bone(side+"Toes"))
		metadata.feet[side] = {"heel":vec(foot.affine_inverse()*Vector3(foot.origin.x,.012,foot.origin.z-.025)),
			"toe":vec(toe.affine_inverse()*Vector3(toe.origin.x,.012,toe.origin.z+.04))}
	var root_bone := sk.find_bone("Root")
	for name: String in build.clips:
		if not player.has_animation(name):
			continue
		var animation := player.get_animation(name)
		animation.loop_mode = Animation.LOOP_NONE
		var n := roundi(animation.length*60)
		var samples: Array = []
		player.play(name)
		var last_root := Vector3.ZERO
		for i in n+1:
			sk.reset_bone_poses()
			player.seek(animation.length*i/n, true)
			var sample := {"root":vec(sk.get_bone_pose_position(root_bone)),"root_yaw":sk.get_bone_pose_rotation(root_bone).get_euler().y}
			for side: String in ["Left","Right"]:
				var heel := sk.get_bone_global_pose(sk.find_bone(side+"Foot"))*unvec(metadata.feet[side].heel)
				var toe := sk.get_bone_global_pose(sk.find_bone(side+"Toes"))*unvec(metadata.feet[side].toe)
				sample[side] = {"world_heel":vec(heel), "world_toe":vec(toe)}
			last_root = sk.get_bone_pose_position(root_bone)
			sk.set_bone_pose(root_bone, Transform3D.IDENTITY)
			for side: String in ["Left","Right"]:
				sample[side].heel = vec(sk.get_bone_global_pose(sk.find_bone(side+"Foot"))*unvec(metadata.feet[side].heel))
				sample[side].toe = vec(sk.get_bone_global_pose(sk.find_bone(side+"Toes"))*unvec(metadata.feet[side].toe))
				sample[side].height = _sole_height(sk, metadata.soles[side])
			samples.append(sample)
		var loop: bool = build.clips[name].loop
		var peak_yaw_rate := 0.0
		for i in range(1,samples.size()):
			peak_yaw_rate = maxf(peak_yaw_rate,absf(angle_difference(float(samples[i-1].root_yaw),float(samples[i].root_yaw)))*60)
		metadata.clips[name] = {"length":animation.length,"loop":loop,"samples":samples,
			"peak_root_angular_speed_rad_s":peak_yaw_rate,
			"ground_speed_m_s":Vector2(last_root.x,last_root.z).length()/animation.length if name in ["Walk","Jog"] else 0.0,
			"source":"100STYLE","source_clip":name.trim_suffix("R")+"L" if name.ends_with("R") else name}
		if name.begins_with("Turn"):
			metadata.clips[name]["exit_walk_phase"] = fposmod(float(build.turn_exit_walk_phase)+(0.5 if name.ends_with("R") else 0.0),1.0)
			var foot_speeds: Array[float] = []
			for i in samples.size():
				var speed := 0.0
				var j := mini(i+1,samples.size()-1)
				for side: String in ["Left","Right"]:
					for marker: String in ["world_heel","world_toe"]:
						speed = maxf(speed,unvec(samples[j][side][marker]).distance_to(unvec(samples[i][side][marker]))*60)
				foot_speeds.append(speed)
			metadata.clips[name]["foot_speed_samples_m_s"] = foot_speeds
		print("ANALYZED ",name," ",n+1," samples")
	var f := FileAccess.open("res://reports/source_motion_samples.json" if source_mode else "res://addons/godot_100style/assets/motion_data.json",FileAccess.WRITE)
	f.store_string(JSON.stringify(metadata,"\t")+"\n")
	model.free()
	quit()
func vec(v: Vector3) -> Array:
	return [v.x,v.y,v.z]
func unvec(v: Array) -> Vector3:
	return Vector3(v[0],v[1],v[2])
