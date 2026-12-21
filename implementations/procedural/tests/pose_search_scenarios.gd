extends "res://tests/scenarios.gd"
## Observe the same skin points through state changes, independent of IK flags.
var search_enabled := true
var material_history: Dictionary = {}
var material_slip := 0.0
var material_observations := 0
var material_penetration := 0.0
var worst_material: Dictionary = {}
var transition_results: Array[Dictionary] = []
var transitions: Array[Dictionary] = []
var trace_enabled := false
var contact_trace: Array[Dictionary] = []
var previous_ankles: Array[Vector3] = []
var previous_ankle_velocities: Array[Vector3] = []
var previous_pins: Array[bool] = []
var unpin_error := 0.0
var unpin_samples := 0

func _ready() -> void:
	cases = [
		{"name":"walk_jog_stop","duration":6.0,"start":Vector3(0,.005,5),"direction":Vector3.FORWARD,"speed":1.4},
		{"name":"interrupt_start","duration":2.5,"start":Vector3(0,.005,5),"direction":Vector3.FORWARD,"speed":1.4},
		{"name":"search_entries","duration":7.0,"start":Vector3(0,.005,5),"direction":Vector3.FORWARD,"speed":1.4},
		{"name":"slow_stop_resume","duration":7.0,"start":Vector3(0,.005,5),"direction":Vector3.FORWARD,"speed":.4}]
	for arg in OS.get_cmdline_user_args():
		if arg == "--search=off":
			search_enabled = false
		if arg == "--trace-contacts":
			trace_enabled = true
	super._ready()
	actor.config.pose_search_enabled = search_enabled
	if not search_enabled:
		actor.animator.pose_search = null
	report_path = "res://reports/pose_search_%s_r%d.json" % ["on" if search_enabled else "off",render_rate]
	if not case_filter.is_empty():
		report_path = report_path.get_basename()+"_"+case_filter.validate_filename()+".json"
	actor.state_changed.connect(func(previous: StringName, current: StringName) -> void:
		transitions.append({"case":String(cases[case_index].name),"time":clock,"previous":String(previous),
			"current":String(current),"actual_speed":actor.actual_velocity.length(),"entry_time":actor.animator.state_time}))

func _physics_process(delta: float) -> void:
	if case_index < cases.size() and cases[case_index].name == "search_entries":
		var t := clock + delta
		cases[case_index].speed = 1.4 if t < 1.2 or (1.5 <= t and t < 2.35) or t >= 5.4 else 2.8 if 2.7 <= t and t < 4.5 else 0.0
	if case_index < cases.size() and cases[case_index].name == "slow_stop_resume":
		var t := clock + delta
		cases[case_index].speed = .4 if t < 3.5 or (4.5 <= t and t < 5.8) else 0.0
	super._physics_process(delta)
	if trace_enabled and is_instance_valid(actor):
		var feet: Array = []
		for i in range(2):
			var foot := actor.skeleton.find_bone("LeftFoot" if i == 0 else "RightFoot")
			var target := actor.skeleton.global_transform*actor.animator.foot_targets[i] if actor.animator.foot_targets.size() == 2 else Transform3D.IDENTITY
			feet.append({"locked":actor.grounding.locked[i],"suspended":actor.grounding._lock_suspended[i],
				"anchor":var_to_str(actor.grounding.anchors[i]),"source_ankle":var_to_str(target.origin),
				"actual_ankle":var_to_str(actor.pose_recorder.final_world_transform*actor.pose_recorder.final_pose[foot].origin),
				"source_clearance":actor.animator.foot_clearance[i],"desired_clearance":actor.grounding._desired_foot_clearance(i),
				"unwarped_skin_clearance":actor.grounding.authored_clearances[i],
				"contact":actor.animator.is_contacting(i),"weight":actor.animator.contacts[i],"release":actor.grounding._lock_release[i]})
		contact_trace.append({"time":clock,"case":String(cases[mini(case_index,cases.size()-1)].name),"state":String(actor.animator.state),"state_time":actor.animator.state_time,
			"scale":actor.animator.effective_stride_scale,"feet":feet})

func _observe_surface_frame(poses: Array, world: Transform3D) -> void:
	var dt := 1.0/physics_rate
	var ankles: Array[Vector3] = []
	var velocities: Array[Vector3] = []
	for i in range(2):
		var bone := actor.skeleton.find_bone("LeftFoot" if i == 0 else "RightFoot")
		ankles.append(world*poses[bone].origin)
		velocities.append((ankles[i]-previous_ankles[i])/dt if previous_ankles.size() == 2 else Vector3.ZERO)
		if previous_pins.size() == 2 and previous_ankle_velocities.size() == 2 and previous_pins[i] and not actor.grounding.locked[i] and actor.animator.state == &"Move" and actor.actual_velocity.length() < .5:
			var error := (ankles[i]-previous_ankles[i]-previous_ankle_velocities[i]*dt).slide(Vector3.UP).length()
			unpin_error = maxf(unpin_error,error)
			unpin_samples += 1
	previous_ankles = ankles
	previous_ankle_velocities = velocities
	previous_pins = actor.grounding.locked.duplicate()
	# Read every low foot vertex and its own imported inverse binds, independent
	# of the reduced samples consumed by the runtime grounding implementation.
	for index in range(full_mesh.points.size()):
		var point: Dictionary = full_mesh.points[index]
		var skinned := Vector3.ZERO
		var left_weight := 0.0
		var right_weight := 0.0
		for influence: Dictionary in point.influences:
			var bind: Dictionary = full_mesh.binds[influence.bind]
			skinned += (poses[bind.index]*(bind.inverse*point.vertex))*float(influence.weight)
			if String(bind.name).begins_with("Left"):
				left_weight += float(influence.weight)
			elif String(bind.name).begins_with("Right"):
				right_weight += float(influence.weight)
		var position_value := world*skinned
		_track_material("Left" if left_weight >= right_weight else "Right",index,position_value,actor.grounding.ray_floor(position_value,.3,.3))

func _track_material(side: String, index: int, world: Vector3, hit: Dictionary) -> void:
	var key := side+str(index)
	if not hit.is_empty():
		material_penetration = maxf(material_penetration,float(hit.position.y)-world.y)
	var contact: bool = not hit.is_empty() and world.y-hit.position.y <= .002
	var previous: Dictionary = material_history.get(key,{})
	if contact:
		if previous.get("contact",false):
			var slip: float = (world-(previous.anchor as Vector3)).slide(hit.normal).length()
			if slip > material_slip:
				material_slip = slip
				var foot := 0 if side == "Left" else 1
				worst_material = {"side":side,"marker":index,"time":clock,"state":String(actor.animator.state),
					"start_time":previous.start_time,"start_state":previous.start_state,"slip_m":slip,
					"ik_weight":actor.animator.contacts[foot],"explicit_contact":actor.animator.is_contacting(foot),
					"locked":actor.grounding.locked[foot],"scale":actor.animator.effective_stride_scale,
					"anchor":[previous.anchor.x,previous.anchor.y,previous.anchor.z],"world":[world.x,world.y,world.z]}
			material_observations += 1
		else:
			previous.anchor = world
			previous.start_time = clock
			previous.start_state = String(actor.animator.state)
	previous.contact = contact
	material_history[key] = previous

func _next_case() -> void:
	if case_index >= 0:
		transition_results.append({"name":cases[case_index].name,"geometric_material_slip_max_m":material_slip,
			"geometric_material_observations":material_observations,"independent_skin_penetration_max_m":material_penetration,"worst":worst_material,
			"low_speed_unpin_prediction_error_m":unpin_error,"low_speed_unpin_samples":unpin_samples})
	material_history.clear()
	material_slip = 0.0
	material_observations = 0
	material_penetration = 0.0
	worst_material = {}
	previous_ankles = []
	previous_ankle_velocities = []
	previous_pins = []
	unpin_error = 0.0
	unpin_samples = 0
	super._next_case()

func _finish() -> void:
	var count := actor.animator.pose_search.search_count if actor.animator.pose_search != null else 0
	super._finish()
	var report: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(report_path))
	var failures: Array = report.failures
	for row: Dictionary in transition_results:
		if int(row.geometric_material_observations) < 20:
			failures.append(row.name+": insufficient geometric contact observations")
		if float(row.geometric_material_slip_max_m) > .02:
			failures.append(row.name+": contact skin slid over 2cm across transitions")
		if float(row.independent_skin_penetration_max_m) > .01:
			failures.append(row.name+": full foot skin penetrated over 1cm")
		if row.name == "slow_stop_resume" and float(row.low_speed_unpin_prediction_error_m) > .01:
			failures.append(row.name+": foot release jumped over 1cm beyond outgoing planar velocity")
		if row.name == "slow_stop_resume" and int(row.low_speed_unpin_samples) < 4:
			failures.append(row.name+": insufficient low-speed foot release observations")
	for row: Dictionary in transitions:
		if row.current == "Idle" and row.actual_speed > .09:
			failures.append("Entered Idle while still moving")
	if search_enabled and count < 4:
		failures.append("Transitions never exercised pose search")
	report["pose_search_enabled"] = search_enabled
	report["search_count"] = count
	report["transition_materials"] = transition_results
	report["independent_material_vertex_count"] = full_mesh.points.size()
	report["transitions"] = transitions
	if trace_enabled:
		report["contact_trace"] = contact_trace
	report["scope"] = "same real skin material across start/stop/re-entry; raw clip database and control guards; not naturalness acceptance"
	report["status"] = "pass" if failures.is_empty() else "fail"
	FileAccess.open(report_path,FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
	print("POSE_SEARCH_TRANSITIONS_COMPLETE searches=",count," failures=",failures)
	get_tree().quit(0 if failures.is_empty() else 1)
