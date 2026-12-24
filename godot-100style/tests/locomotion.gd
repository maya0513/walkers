extends SceneTree
## Direction, stopping and foot-order regressions independent of the demo UI.
var actor: Godot100StyleCharacter
var checks: Dictionary = {}
var failures: Array[String] = []
var turn_metrics: Dictionary = {}
var sample_moving_support := false
var evaluated_pose: Dictionary = {}
var evaluated_world_feet: Dictionary = {}
func _initialize() -> void:
	call_deferred("run")
func check(name: String, ok: bool, details: Variant = null) -> void:
	checks[name] = {"pass":ok,"details":details}
	if not ok: failures.append(name)
	print("PASS " if ok else "FAIL ",name," ",details)
func frames(n: int, direction := Vector3.ZERO, jogging := false) -> void:
	for i in n:
		actor.set_move_input(direction,jogging)
		await physics_frame
func place() -> void:
	actor.teleport(Vector3(0,.025,0))
	actor.visual.rotation.y = 0
	await frames(15)
func sample_turn_feet() -> void:
	# Sample after the native modifiers, not just the imported animation.
	evaluated_pose.clear()
	var pelvis := actor.skeleton.get_bone_global_pose(actor.skeleton.find_bone("Hips")).origin
	for b in actor.skeleton.get_bone_count():
		evaluated_pose[String(actor.skeleton.get_bone_name(b))] = actor.skeleton.get_bone_global_pose(b).origin-pelvis
	for side: String in ["Left","Right"]:
		evaluated_world_feet[side] = actor.skeleton.global_transform*actor.skeleton.get_bone_global_pose(actor.skeleton.find_bone(side+"Foot")).origin
	if turn_metrics.is_empty() or (not String(actor.state).begins_with("Turn") and not (sample_moving_support and actor.state==&"Move")):
		return
	var sk := actor.skeleton
	var hips := sk.global_transform*sk.get_bone_global_pose(sk.find_bone("Hips")).origin
	for leg: Dictionary in actor.grounding.legs:
		if sample_moving_support and actor.grounding._contact_weight(leg.side)<.5:
			continue
		var foot := sk.global_transform*sk.get_bone_global_pose(leg.foot)
		var heel: Vector3 = foot*leg.heel_marker
		var tip: Vector3 = sk.global_transform*(sk.get_bone_global_pose(leg.toe)*leg.toe_marker)
		var v: Vector3 = actor.visual.global_basis.inverse()*(tip-heel)
		var sign_side := 1.0 if leg.side=="Left" else -1.0
		var outward := sign_side*rad_to_deg(atan2(v.x,v.z))
		var ankle: Vector3 = actor.visual.global_basis.inverse()*(foot.origin-hips)
		turn_metrics.outward_min = minf(turn_metrics.outward_min,outward)
		if sign_side*ankle.x < turn_metrics.ankle_lateral_min:
			turn_metrics["minimum_ankle_sample"] = {"side":leg.side,"state":String(actor.state),"clip_time":actor.playback.get_current_play_position(),"contact":actor.grounding._contact_weight(leg.side),"locked":leg.locked}
		turn_metrics.ankle_lateral_min = minf(turn_metrics.ankle_lateral_min,sign_side*ankle.x)
		turn_metrics.samples += 1
func run() -> void:
	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(200,.2,200)
	collider.shape = shape
	floor_body.position.y = -.1
	floor_body.add_child(collider)
	root.add_child(floor_body)
	actor = load("res://addons/godot_100style/gray_humanoid.tscn").instantiate()
	root.add_child(actor)
	actor.skeleton.skeleton_updated.connect(sample_turn_feet)
	await frames(20)
	# All stop phases, including both mirrored stop entries. Root-only checks
	# missed the 1.14m sideways braking action in the previous release.
	for jogging: bool in [false,true]:
		for phase: int in 8:
			await place()
			await frames(180+roundi(phase*60*(actor.motion_data.clips.Jog.length if jogging else actor.motion_data.clips.Walk.length)/8),Vector3(0,0,1),jogging)
			var start := actor.position
			var heading := actor.visual.rotation.y
			var lateral := 0.0
			var peak_speed := 0.0
			for i in 120:
				actor.set_move_input(Vector3.ZERO)
				await physics_frame
				lateral = maxf(lateral,absf(actor.position.x-start.x))
				peak_speed = maxf(peak_speed,Vector2(actor.actual_velocity.x,actor.actual_velocity.z).length())
			var key := ("jog" if jogging else "walk")+"_stop_phase_"+str(phase)
			check(key+"_forward_only",lateral<.001,{"lateral_m":lateral,"forward_m":actor.position.z-start.z})
			check(key+"_settles",actor.state==&"Idle" and actor.actual_velocity.length()<.01 and absf(angle_difference(heading,actor.visual.rotation.y))<.001,{"state":actor.state,"peak_speed":peak_speed})
	# Angle boundaries and both directions must follow one continuous pivot,
	# without a final spin while standing or a moment of inward-pointing feet.
	for degrees: float in [-180.,-179.,-135.,-113.,-112.,-90.,-45.,-36.,36.,45.,90.,112.,113.,135.,179.,180.]:
		await place()
		var direction := Vector3(sin(deg_to_rad(degrees)),0,cos(deg_to_rad(degrees)))
		var previous_yaw := actor.visual.rotation.y
		var backward := 0.0
		var peak_yaw_step := 0.0
		var idle_rotation := 0.0
		var travel := 0.0
		var rotation_sign := signf(degrees)
		turn_metrics = {"outward_min":INF,"ankle_lateral_min":INF,"samples":0}
		for i in 360:
			var old_state := actor.state
			actor.set_move_input(direction)
			await physics_frame
			var step := angle_difference(previous_yaw,actor.visual.rotation.y)
			if String(actor.state).begins_with("Turn"):
				# Exactly 180 degrees is an ambiguous shortest-path tie. Follow the
				# chosen L/R clip; +/-179 additionally exercise both actual directions.
				rotation_sign = 1.0 if String(actor.state).ends_with("L") else -1.0
			peak_yaw_step = maxf(peak_yaw_step,absf(step))
			backward += maxf(0,-step*rotation_sign)
			if old_state==&"Idle" and actor.state==&"Idle": idle_rotation += absf(step)
			if String(actor.state).begins_with("Turn"):
				travel = maxf(travel,Vector2(actor.position.x,actor.position.z).length())
			previous_yaw = actor.visual.rotation.y
			if actor.state==&"Move":break
		var key := "turn_"+str(degrees)
		check(key+"_finishes_with_step",actor.state==&"Move" and actor.visual.basis.z.dot(direction)>.9999,{"state":actor.state,"heading_error_degrees":rad_to_deg(acos(clampf(actor.visual.basis.z.dot(direction),-1,1)))})
		check(key+"_monotonic_stepping_turn",backward<.001 and travel<1.6 and idle_rotation<.001 and peak_yaw_step<=actor.config.pivot_angular_speed/60+.001,{"backward_degrees":rad_to_deg(backward),"travel_m":travel,"idle_rotation_degrees":rad_to_deg(idle_rotation),"peak_step_degrees":rad_to_deg(peak_yaw_step)})
		check(key+"_feet_open",turn_metrics.samples>=20 and turn_metrics.outward_min>=-.1 and turn_metrics.ankle_lateral_min>=.005,turn_metrics.duplicate())
		turn_metrics.clear()
	# Verify the actual turn-to-walk join as well as the standalone endpoint.
	# A phase mismatch can jump a foot even when both clips pass static checks.
	for degrees: float in [-180.,-90.,90.,180.]:
		await place()
		var direction := Vector3(sin(deg_to_rad(degrees)),0,cos(deg_to_rad(degrees)))
		var previous: Dictionary = evaluated_world_feet.duplicate()
		var peak_step := 0.0
		var peak_details: Dictionary = {}
		var walking_frames := 0
		for i in 180:
			await frames(1,direction)
			for side: String in previous:
				var step := (evaluated_world_feet[side] as Vector3).distance_to(previous[side])
				if step>peak_step:
					peak_step=step
					peak_details={"frame":i,"side":side,"state":String(actor.state),"clip_time":actor.playback.get_current_play_position(),"velocity":actor.actual_velocity}
			previous = evaluated_world_feet.duplicate()
			if actor.state==&"Move":walking_frames += 1
			if walking_frames>=12:break
		check("turn_walk_join_"+str(degrees),walking_frames>=12 and peak_step<.12,{"maximum_ankle_step_per_60hz_frame_m":peak_step,"walking_frames":walking_frames,"peak":peak_details})
	# Braking must be interruptible by the latest input, rather than completing
	# a queued one-second stop before accepting a fresh movement request.
	for jogging: bool in [false,true]:
		for wait_frames: int in [8,45]:
			await place()
			await frames(180,Vector3(0,0,1),jogging)
			await frames(wait_frames)
			await frames(2,Vector3(0,0,1),jogging)
			check(("jog" if jogging else "walk")+"_resume_stop_"+str(wait_frames),not String(actor.state).begins_with("Stop"),actor.state)
	await place()
	await frames(45,Vector3(0,0,1),true)
	await frames(2)
	check("released_jog_start_brakes_as_jog",String(actor.state).begins_with("StopJog"),actor.state)
	await frames(120)
	check("released_start_settles",actor.state==&"Idle",actor.state)
	for jogging: bool in [false,true]:
		for degrees: float in [-30.,30.]:
			await place()
			await frames(190,Vector3(0,0,1),jogging)
			turn_metrics = {"outward_min":INF,"ankle_lateral_min":INF,"samples":0}
			sample_moving_support = true
			await frames(60,Vector3(sin(deg_to_rad(degrees)),0,cos(deg_to_rad(degrees))),jogging)
			sample_moving_support = false
			check(("jog" if jogging else "walk")+"_steering_"+str(degrees)+"_support_feet_open",turn_metrics.samples>=10 and turn_metrics.outward_min>=-.2,turn_metrics.duplicate())
			turn_metrics.clear()
	# Input acceptance and natural completion are separate contracts. Do not
	# compress a captured turn to satisfy a short full-heading deadline.
	for moving: bool in [false,true]:
		for jogging: bool in [false,true]:
			for degrees: float in [-180.,-90.,90.,180.]:
				await place()
				if moving: await frames(180,Vector3(0,0,1),jogging)
				var direction := Vector3(sin(deg_to_rad(degrees)),0,cos(deg_to_rad(degrees)))
				var response := -1.0
				var first_turn_motion := -1.0
				var maximum_turn_rate := 0.0
				for i in 210:
					await frames(1,direction,jogging)
					if String(actor.state).begins_with("Turn"):
						maximum_turn_rate = maxf(maximum_turn_rate,float(actor.animation_tree.get("parameters/Rate/scale")))
						if first_turn_motion < 0.0 and Vector2(actor.actual_velocity.x,actor.actual_velocity.z).length()>.03:
							first_turn_motion = (i+1)/60.0
					if actor.actual_velocity.dot(direction)>.1 and actor.visual.basis.z.dot(direction)>.99:
						response = (i+1)/60.0
						break
				var clip := "Turn90L" if absf(degrees)<100 else "Turn180L"
				var limit := float(actor.motion_data.clips[clip].length)+.20+(.40 if moving else 0.)
				check("response_"+str(moving)+"_"+str(jogging)+"_"+str(degrees),response>0 and response<=limit and first_turn_motion>0 and first_turn_motion<=.25+(.40 if moving else 0.) and maximum_turn_rate<=1.001,{"seconds_to_heading":response,"limit_s":limit,"first_turn_motion_s":first_turn_motion,"maximum_turn_rate":maximum_turn_rate})
	# The old Idle shortcut passed state/speed checks but pinned mid-swing feet
	# forever. Compare every post-IK joint to a fresh resting pose after taps.
	await place()
	await frames(60)
	var reference: Dictionary = evaluated_pose.duplicate()
	for jogging: bool in [false,true]:
		for degrees: float in [0.,-90.,90.,180.]:
			for count: int in [1,3,6,12,20,35,45]:
				await place()
				await frames(count,Vector3(sin(deg_to_rad(degrees)),0,cos(deg_to_rad(degrees))),jogging)
				await frames(120)
				var error := 0.0
				var foot_error := 0.0
				for bone: String in reference:
					error = maxf(error,(evaluated_pose[bone] as Vector3).distance_to(reference[bone]))
					if bone.ends_with("Foot"):
						var d: Vector3 = evaluated_pose[bone]-reference[bone]
						foot_error = maxf(foot_error,Vector2(d.x,d.z).length())
				# Jolt's 4mm floor margin can change knee bend by about 1cm.
				# Horizontal ankle placement must still recover within 2mm.
				check("tap_pose_"+str(jogging)+"_"+str(degrees)+"_"+str(count),actor.state==&"Idle" and error<.015 and foot_error<.002,{"joint_error_m":error,"foot_horizontal_error_m":foot_error,"state":actor.state})
	# Repeated input during a fade, and small analogue input, must also settle.
	for strength: float in [.10,.25,1.0]:
		await place()
		for i in 6:
			await frames(3,Vector3(0,0,strength))
			await frames(3)
		await frames(120)
		var error := 0.0
		var foot_error := 0.0
		for bone: String in reference:
			error = maxf(error,(evaluated_pose[bone] as Vector3).distance_to(reference[bone]))
			if bone.ends_with("Foot"):
				var d: Vector3 = evaluated_pose[bone]-reference[bone]
				foot_error = maxf(foot_error,Vector2(d.x,d.z).length())
		check("repeated_tap_pose_"+str(strength),actor.state==&"Idle" and error<.015 and foot_error<.002,{"joint_error_m":error,"foot_horizontal_error_m":foot_error,"state":actor.state})
	for speed: float in [.5,1.5]:
		actor.config.playback_speed = speed
		await place()
		await frames(480,Vector3(0,0,-1))
		check("turn_playback_rate_"+str(speed),actor.state==&"Move" and actor.visual.basis.z.dot(Vector3(0,0,-1))>.999,actor.state)
	actor.config.playback_speed = 1
	var report := {"status":"pass" if failures.is_empty() else "fail","failures":failures,"checks":checks,
		"method":"Headless Jolt / 60Hz; eight release phases per gait, angle boundaries, post-native-IK foot directions, stop interruption, measured turn response time, all-joint resting poses after 1-45 frame taps and repeated/analogue input.",
		"asset_sha256":FileAccess.get_sha256("res://addons/godot_100style/assets/gray_humanoid.glb"),
		"controller_sha256":FileAccess.get_sha256("res://addons/godot_100style/character.gd"),
		"grounding_sha256":FileAccess.get_sha256("res://addons/godot_100style/foot_targets.gd")}
	var file := FileAccess.open("res://reports/locomotion_validation.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t")+"\n")
	print("LOCOMOTION ",report.status," ",failures)
	quit(0 if failures.is_empty() else 1)
