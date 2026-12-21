extends SceneTree
## Engine-evaluated FK is the oracle, independent of the search's track sampler.
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var actor: HumanoidMotor = load("res://addons/walkers/character.tscn").instantiate()
	root.add_child(actor)
	actor.set_physics_process(false)
	actor.presentation.set_process(false)
	actor.animator.tree.active = false
	var search: LocomotionPoseSearch = actor.animator.pose_search
	var maximum := 0.0
	var observations := 0
	var results: Dictionary = {}
	for clip: String in actor.animator.metadata.clips:
		var info: Dictionary = actor.animator.metadata.clips[clip]
		var error := 0.0
		for fraction in [0.0,.19,.43,.77,.99]:
			var time: float = float(info.duration)*fraction
			actor.animator.player.play(clip)
			actor.animator.player.seek(time,true)
			actor.animator.player.advance(0)
			var expected: Array[Vector3] = []
			for name in LocomotionPoseSearch.FEATURE_BONES:
				expected.append(actor.skeleton.get_bone_global_pose(actor.skeleton.find_bone(name)).origin)
			var actual := search.sample_positions(clip,time)
			for i in range(expected.size()):
				error = maxf(error,expected[i].distance_to(actual[i]))
				var unchanged := actor.skeleton.get_bone_global_pose(actor.skeleton.find_bone(LocomotionPoseSearch.FEATURE_BONES[i])).origin
				if unchanged != expected[i]:
					failures.append("Sampling mutated the live skeleton")
			observations += expected.size()
		maximum = maxf(maximum,error)
		results[clip] = error
	if maximum > .00002:
		failures.append("Pose database sampler disagrees with actual AnimationPlayer FK")
	var animation: Animation = search.animations.Walk
	var disabled_track := -1
	for i in range(animation.get_track_count()):
		if animation.track_get_type(i) == Animation.TYPE_ROTATION_3D and String(animation.track_get_path(i).get_subname(0)) == "LeftUpperLeg":
			disabled_track = i
			break
	var disabled_error := 0.0
	search._index_clip("Walk")
	if disabled_track < 0:
		failures.append("Missing track-enable regression fixture")
	else:
		animation.track_set_enabled(disabled_track,false)
		if search.database.has("Walk"):
			failures.append("Animation edit retained stale pose-search features")
		actor.animator.player.stop()
		actor.skeleton.reset_bone_poses()
		actor.animator.player.play("Walk")
		actor.animator.player.seek(.43,true)
		actor.animator.player.advance(0)
		var sampled := search.sample_positions("Walk",.43)
		for i in range(sampled.size()):
			var actual := actor.skeleton.get_bone_global_pose(actor.skeleton.find_bone(LocomotionPoseSearch.FEATURE_BONES[i])).origin
			disabled_error = maxf(disabled_error,actual.distance_to(sampled[i]))
		if disabled_error > .00002:
			failures.append("Disabled animation track still contributes to sampled FK")
		animation.track_set_enabled(disabled_track,true)
	var matches: Array = []
	for clip in ["Walk","Jog","StopWalkL"]:
		search._index_clip(clip)
		var rows: Array = search.database[clip]
		var row: Dictionary = rows[rows.size()/3]
		search.query = {"features":row.features.duplicate(),"contacts":row.contacts.duplicate()}
		var answer := search.search(["Walk","Jog","StopWalkL"],clip)
		if answer.clip != clip or absf(float(answer.time)-float(row.time)) > .000001:
			failures.append("Correct pose not retrieved from competing motions: "+clip)
		matches.append(answer)
	# Identical pose features with different planted feet must honour contact.
	var fixture := PackedFloat32Array()
	fixture.resize(20)
	search.metadata.clips["fixtureA"] = {"duration":1.0}
	search.metadata.clips["fixtureB"] = {"duration":1.0}
	search.database["fixtureA"] = [{"clip":"fixtureA","time":0.0,"features":fixture,"contacts":[true,false]}]
	search.database["fixtureB"] = [{"clip":"fixtureB","time":0.0,"features":fixture,"contacts":[false,true]}]
	search.query = {"features":fixture,"contacts":[true,false]}
	if search.search(["fixtureA","fixtureB"],"fixtureB").clip != "fixtureA":
		failures.append("Pose search ignored the planted foot")
	search.reset_capture()
	if not search.query.is_empty() or not search._previous.is_empty():
		failures.append("Reset retained pose/velocity history")
	var report := {"status":"pass" if failures.is_empty() else "fail","godot":Engine.get_version_info().string,
		"scope":"live FK equivalence, retrieval, support preference and reset; not motion naturalness acceptance",
		"feature_position_observations":observations,"maximum_position_error_m":maximum,"per_clip_error_m":results,
		"disabled_track_position_error_m":disabled_error,
		"retrieved_poses":matches,"failures":failures}
	FileAccess.open("res://reports/pose_search_contract.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
	print("POSE_SEARCH_COMPLETE errors=",maximum," failures=",failures)
	actor.queue_free()
	quit(0 if failures.is_empty() else 1)
