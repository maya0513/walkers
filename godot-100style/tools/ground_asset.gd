extends SceneTree
var _final_poses:Array[Transform3D]=[]
var _final_globals:Array[Transform3D]=[]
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
				result[side].append({"bone": name, "point": vec(inv*Vector3(x, low.y, z))})
	return result

func _sole_height(sk: Skeleton3D, support: Array, poses: Array[Transform3D] = []) -> float:
	var lowest := INF
	for marker: Dictionary in support:
		var bi := sk.find_bone(marker.bone)
		var pose := sk.get_bone_global_pose(bi) if poses.is_empty() else poses[bi]
		lowest = minf(lowest, (pose*unvec(marker.point)).y)
	return lowest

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
	# Offline seeks must evaluate the requested sample, never a previous tick.
	set_physics_interpolation_enabled(false)
	call_deferred("bake")
func bake() -> void:
	var doc:=GLTFDocument.new()
	var state:=GLTFState.new()
	state.bake_fps=60
	assert(doc.append_from_file("res://source/retargeting/symmetric.glb",state)==OK)
	var model:=doc.generate_scene(state,60.0)
	root.add_child(model)
	var sk:Skeleton3D=model.find_children("*","Skeleton3D",true,false)[0]
	var player:AnimationPlayer=model.find_children("*","AnimationPlayer",true,false)[0]
	player.callback_mode_process=AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	sk.modifier_callback_mode_process=Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	sk.skeleton_updated.connect(_capture_pose.bind(sk))
	var source:AnimationLibrary=player.get_animation_library("").duplicate(true)
	var output:=AnimationLibrary.new()
	var support:=_support_geometry(model,sk)
	var solvers:={"Left":_flat_ik(sk,"Left"),"Right":_flat_ik(sk,"Right")}
	var report:={"solver":"Godot TwoBoneIK3D + CopyTransformModifier3D","fps":60,"clips":{}}
	var turn_edits: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://source/retargeting/turn_foot_targets.json"))
	var turn_targets: Dictionary = turn_edits.clips
	for name:StringName in source.get_animation_list():
		if name==&"RESET":continue
		var original:=source.get_animation(name)
		original.loop_mode=Animation.LOOP_NONE
		player.get_animation(name).loop_mode=Animation.LOOP_NONE
		var n:=roundi(original.length*60)
		var minimum:=INF
		player.play(name)
		for i in n+1:
			sk.reset_bone_poses()
			player.seek(original.length*i/n,true)
			for side:String in ["Left","Right"]:
				minimum=minf(minimum,_sole_height(sk,support[side]))
		var offset:float=.006-minimum if name in [&"Idle",&"Walk",&"Jog"] else 0.0
		var animation:=Animation.new()
		animation.length=original.length
		animation.step=1./60
		for b in sk.get_bone_count():
			for type in [Animation.TYPE_POSITION_3D,Animation.TYPE_ROTATION_3D,Animation.TYPE_SCALE_3D]:
				var tr:=animation.add_track(type)
				animation.track_set_path(tr,NodePath(String(model.get_path_to(sk))+":"+sk.get_bone_name(b)))
		var max_lift:=0.
		var previous_turn_yaw := 0.0
		for i in n+1:
			var t:float=original.length*i/n
			sk.reset_bone_poses()
			player.seek(t,true)
			var hips:=sk.find_bone("Hips")
			sk.set_bone_pose_position(hips,sk.get_bone_pose_position(hips)+Vector3.UP*offset)
			var captured_feet: Dictionary = {}
			var captured_poles: Dictionary = {}
			if String(name).begins_with("Turn"):
				# Retain the captured foot placements and their lead/follow order.
				# The source hips swivel before the opening foot; using that as the
				# body's root turns the planted feet inward. Center the body heading
				# between the reference-corrected sole directions, then use native
				# TwoBoneIK/CopyTransform to preserve the captured foot targets.
				var forward := Vector3.ZERO
				for side: String in ["Left","Right"]:
					var foot := sk.get_bone_global_pose(sk.find_bone(side+"Foot"))
					var toe := sk.get_bone_global_pose(sk.find_bone(side+"Toes"))
					var toe_local := foot.affine_inverse()*toe
					var q: Array = turn_edits.rotation_corrections[String(name)][i][side]
					foot.basis = Basis(Quaternion(q[0],q[1],q[2],q[3]))*foot.basis
					toe = foot*toe_local
					var rest := sk.get_bone_global_rest(sk.find_bone(side+"Foot"))
					var toe_rest := sk.get_bone_global_rest(sk.find_bone(side+"Toes"))
					var heel := foot*(rest.affine_inverse()*Vector3(rest.origin.x,.012,rest.origin.z-.025))
					var tip := toe*(toe_rest.affine_inverse()*Vector3(toe_rest.origin.x,.012,toe_rest.origin.z+.04))
					var direction := tip-heel
					forward += Vector3(direction.x,0,direction.z).normalized()
					foot.origin = unvec(turn_targets[String(name)][i][side])
					captured_feet[side] = foot
					var hip := sk.get_bone_global_pose(sk.find_bone(side+"UpperLeg")).origin
					# Give the native solver a stable forward pole. A nearly straight
					# knee cannot define a reliable plane, especially after replacing
					# the captured ankle with the stance-corrected goal.
					var knee_forward := Vector3(direction.x,0,direction.z).normalized()
					captured_poles[side] = (hip+foot.origin)*.5+knee_forward*.6
				var turn_sign := 1.0 if String(name).ends_with("L") else -1.0
				var yaw := atan2(forward.x,forward.z)*turn_sign
				if yaw < -PI*.5 and previous_turn_yaw > PI*.5:
					yaw += TAU
				if i > n-8:
					var blend := smoothstep(0.0,1.0,float(i-(n-8))/8.0)
					yaw = lerpf(yaw,PI if "180" in String(name) else PI*.5,blend)
				# Small capture/endpoint wiggles must not reverse an intended turn.
				# This edits only the root curve; native solvers retain foot targets.
				yaw = clampf(yaw,previous_turn_yaw,PI if "180" in String(name) else PI*.5)
				previous_turn_yaw = yaw
				sk.set_bone_pose_rotation(sk.find_bone("Root"),Quaternion(Vector3.UP,yaw*turn_sign))
			for side:String in ["Left","Right"]:
				var solver:Dictionary=solvers[side]
				var foot:Transform3D=captured_feet[side] if captured_feet.has(side) else sk.get_bone_global_pose(sk.find_bone(side+"Foot"))
				var knee:=sk.get_bone_global_pose(sk.find_bone(side+"LowerLeg")).origin
				var hip:=sk.get_bone_global_pose(sk.find_bone(side+"UpperLeg")).origin
				var bend:=knee-(hip+foot.origin)*.5
				var sole := _sole_height(sk,support[side])
				if captured_feet.has(side):
					# The source ankle goal can differ from the rotation-retargeted
					# ankle. Evaluate plantar markers at that goal before floor lift.
					var correction := foot*sk.get_bone_global_pose(sk.find_bone(side+"Foot")).affine_inverse()
					sole = INF
					for marker: Dictionary in support[side]:
						var point := correction*(sk.get_bone_global_pose(sk.find_bone(marker.bone))*unvec(marker.point))
						sole = minf(sole,point.y)
				var lift:=maxf(0,.006-sole)
				max_lift=maxf(max_lift,lift)
				solver.target.transform=foot
				solver.target.position.y+=lift
				solver.ik.influence=1.0 if lift>0.00001 or not captured_feet.is_empty() else 0.0
				solver.rotate.influence=solver.ik.influence
				solver.pole.position=captured_poles[side] if captured_poles.has(side) else knee+(bend.normalized()*.5 if bend.length()>.005 else Vector3(0,0,.5))
			_final_poses.clear()
			sk.advance(1./60)
			await process_frame
			await process_frame
			if _final_poses.is_empty():_capture_pose(sk)
			for b in sk.get_bone_count():
				animation.position_track_insert_key(b*3,t,_final_poses[b].origin)
				animation.rotation_track_insert_key(b*3+1,t,_final_poses[b].basis.get_rotation_quaternion())
				animation.scale_track_insert_key(b*3+2,t,_final_poses[b].basis.get_scale())
		output.add_animation(name,animation)
		report.clips[name]={"raw_minimum_sole_m":minimum,"constant_hips_offset_m":offset,"max_ankle_lift_m":max_lift}
		print("GROUND_BAKED ",name," lift=",max_lift)
	player.stop()
	for solver:Dictionary in solvers.values():
		for node:Node in solver.values():node.free()
	player.remove_animation_library("")
	player.add_animation_library("",output)
	sk.reset_bone_poses()
	var document:=GLTFDocument.new()
	document.root_node_mode=GLTFDocument.ROOT_NODE_MODE_MULTI_ROOT
	var result:=GLTFState.new()
	result.bake_fps=60
	assert(document.append_from_scene(model,result)==OK)
	assert(document.write_to_filesystem(result,"res://addons/godot_100style/assets/gray_humanoid.glb")==OK)
	var file:=FileAccess.open("res://reports/ground_bake.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t")+"\n")
	model.free()
	quit()
func vec(v:Vector3)->Array:return [v.x,v.y,v.z]
func unvec(v:Array)->Vector3:return Vector3(v[0],v[1],v[2])
