extends SceneTree
## Compare the actual pre-IK AnimationTree result to the requested clip phase.
var actor: HumanoidMotor

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var stage: Node3D = load("res://demo/main.tscn").instantiate()
	root.add_child(stage)
	stage.adapter.set_physics_process(false)
	actor = stage.player
	actor.presentation.set_process(false)
	var reports: Dictionary = {}
	var failures: Array[String] = []
	for clip in ["Walk","Jog"]:
		actor.reset_at(Vector3(12,.005,5),0)
		var animation: Animation = actor.animator.player.get_animation(clip)
		var disabled_track := -1
		var disabled_observations := 0
		if clip == "Walk":
			for i in range(animation.get_track_count()):
				if animation.track_get_type(i) == Animation.TYPE_ROTATION_3D and String(animation.track_get_path(i).get_subname(0)) == "LeftUpperLeg":
					disabled_track = i
					break
		var sums := [0.0,0.0,0.0,0.0,0.0]
		var count := 0
		for frame in range(180):
			if frame == 150 and disabled_track >= 0:
				# Exercise the supported deterministic AnimationTree path without
				# resetting the Skeleton or clearing the outgoing moving pose.
				animation.track_set_enabled(disabled_track,false)
			actor.set_move_intent(Vector3.FORWARD,1.4 if clip == "Walk" else 2.8)
			await physics_frame
			await process_frame
			if frame < 100 or actor.animator.state != &"Move":
				continue
			var globals: Array[Transform3D] = []
			for i in range(actor.skeleton.get_bone_count()):
				var parent := actor.skeleton.get_bone_parent(i)
				var local: Transform3D = actor.presentation.physics_pose[i]
				globals.append(local if parent < 0 else globals[parent]*local)
			var rate: float = actor.animator.stride_warp.phase_rate
			for k in range(5):
				var phase := actor.animator.phase+(k-2)*rate/60.0
				var source := actor.animator.pose_library.sample_positions(clip,phase*float(actor.animator.metadata.clips[clip].duration))
				for i in range(LocomotionPoseSearch.FEATURE_BONES.size()):
					var bone := actor.skeleton.find_bone(LocomotionPoseSearch.FEATURE_BONES[i])
					sums[k] += globals[bone].origin.distance_to(source[i])
			count += LocomotionPoseSearch.FEATURE_BONES.size()
			if frame >= 150 and disabled_track >= 0:
				disabled_observations += LocomotionPoseSearch.FEATURE_BONES.size()
		if disabled_track >= 0:
			animation.track_set_enabled(disabled_track,true)
		if clip == "Walk" and disabled_observations < 100:
			failures.append("Missing deterministic disabled-track observations")
		for i in range(sums.size()):
			sums[i] /= maxi(count,1)
		if count < 30 or sums[2] > .00002 or sums.min() != sums[2]:
			failures.append(clip+": requested phase disagrees with actual AnimationTree FK")
		reports[clip] = {"offsets_in_physics_frames":[-2,-1,0,1,2],"mean_position_errors_m":sums,"observations":count,"disabled_track_observations_without_pose_reset":disabled_observations}
	var report := {"status":"pass" if failures.is_empty() else "fail","failures":failures,"scope":"AnimationTree raw FK vs source sampler at requested and neighbouring phases","godot":Engine.get_version_info().string,"clips":reports}
	FileAccess.open("res://reports/animation_phase_alignment.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
	print("ANIMATION_PHASE_DIAGNOSTIC ",report)
	quit(0 if failures.is_empty() else 1)
