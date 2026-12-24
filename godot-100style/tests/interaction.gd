extends SceneTree
## Real InputMap replay. Rendering is unnecessary; this is a physics regression.
var demo: Node3D
var actor: Godot100StyleCharacter
var checks: Dictionary = {}
var failures: Array[String] = []
var foot_angles: Dictionary = {}
func _initialize() -> void:
	call_deferred("run")
func check(name: String, ok: bool, details: Variant = null) -> void:
	checks[name] = {"pass":ok,"details":details}
	if not ok: failures.append(name)
	print("PASS " if ok else "FAIL ",name," ",details)
func frames(n: int) -> void:
	for i in n: await physics_frame
func measure_feet() -> void:
	for leg: Dictionary in actor.grounding.legs:
		var sk := actor.skeleton
		var heel: Vector3 = sk.global_transform*(sk.get_bone_global_pose(leg.foot)*leg.heel_marker)
		var toe: Vector3 = sk.global_transform*(sk.get_bone_global_pose(leg.toe)*leg.toe_marker)
		var direction: Vector3 = actor.visual.global_basis.inverse()*(toe-heel)
		foot_angles[leg.side] = rad_to_deg(atan2(direction.x,direction.z))*(1 if leg.side=="Left" else -1)
func release() -> void:
	for key: String in ["move_forward","move_back","move_left","move_right","jog"]:
		Input.action_release(key)
func reset() -> void:
	release()
	demo.reset()
	await frames(15)
func run() -> void:
	demo = load("res://demo/main.tscn").instantiate()
	root.add_child(demo)
	actor = demo.actor
	actor.skeleton.skeleton_updated.connect(measure_feet)
	# Keep controls/camera/UI real, with a large empty floor for long holds.
	demo.stage.queue_free()
	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(200,.2,200)
	collider.shape = shape
	floor_body.position.y = -.1
	floor_body.add_child(collider)
	root.add_child(floor_body)
	await frames(20)
	for key: String in ["move_left","move_right","move_forward","move_back"]:
		await reset()
		var origin := actor.position
		var previous_yaw := actor.visual.rotation.y
		var yaw_travel := 0.0
		var turn_travel := 0.0
		var turn_start := actor.position
		var turn_count := 0
		var in_turn := false
		Input.action_press(key)
		for i in 600:
			await physics_frame
			yaw_travel += absf(angle_difference(previous_yaw,actor.visual.rotation.y))
			previous_yaw = actor.visual.rotation.y
			if String(actor.state).begins_with("Turn"):
				if not in_turn:
					turn_count += 1
					turn_start = actor.position
				in_turn = true
				turn_travel = maxf(turn_travel,Vector2(actor.position.x-turn_start.x,actor.position.z-turn_start.z).length())
			else: in_turn = false
		var expected := actor._move_input.normalized()
		var forward := actor.visual.global_basis.z
		var displacement := actor.position-origin
		check(key+"_faces_input",forward.dot(expected)>.999,forward.dot(expected))
		check(key+"_does_not_orbit",turn_count<=1 and yaw_travel<PI+.25,{"turns":turn_count,"yaw_degrees":rad_to_deg(yaw_travel)})
		check(key+"_bounded_stepping_turn",turn_travel<1.6,turn_travel)
		check(key+"_walks_forward",actor.state==&"Move" and actor.actual_velocity.normalized().dot(forward)>.99 and displacement.dot(expected)>5,actor.position)
		release()
		await frames(150)
		check(key+"_stops",actor.state==&"Idle" and actor.actual_velocity.length()<.01)
		check(key+"_idle_feet_symmetric",absf(foot_angles.Left-foot_angles.Right)<1 and minf(foot_angles.Left,foot_angles.Right)>=0 and maxf(foot_angles.Left,foot_angles.Right)<20,foot_angles.duplicate())
	for keys: Array in [["move_forward","move_left"],["move_forward","move_right"],["move_back","move_left"],["move_back","move_right"]]:
		await reset()
		for key: String in keys: Input.action_press(key)
		await frames(360)
		var forward := actor.visual.global_basis.z
		var speed := Vector2(actor.actual_velocity.x,actor.actual_velocity.z).length()
		check("diagonal_"+str(keys),actor.state==&"Move" and forward.dot(actor._move_input.normalized())>.999 and absf(speed-actor.walk_speed)<.01,{"state":actor.state,"speed":speed})
		check("visual_root_upright_"+str(keys),absf(actor.visual.rotation.x)<.0001 and absf(actor.visual.rotation.z)<.0001,actor.visual.rotation)
	# Releasing a pivot must not complete a queued 90/180 degree turn.
	await reset()
	Input.action_press("move_right")
	await frames(12)
	Input.action_release("move_right")
	await frames(20)
	check("released_turn_returns_idle",actor.state==&"Idle",actor.state)
	# Input after focus loss must never remain stuck, including camera drag.
	await reset()
	Input.action_press("move_forward")
	Input.action_press("jog")
	await frames(100)
	demo.camera_rig._dragging = true
	demo.propagate_notification(MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(150)
	check("focus_loss_releases_movement",actor.state==&"Idle" and actor._move_input.is_zero_approx(),actor.state)
	check("focus_loss_releases_camera",not demo.camera_rig._dragging)
	# Brief starts and interrupted/reversed pivots must settle, without a state loop.
	for count: int in [1,5,15,30,60]:
		await reset()
		Input.action_press("move_forward")
		await frames(count)
		release()
		await frames(150)
		check("tap_%d_settles"%count,actor.state==&"Idle" and actor.actual_velocity.length()<.01)
	await reset()
	Input.action_press("move_left")
	await frames(25)
	Input.action_release("move_left")
	Input.action_press("move_right")
	var wanted: Vector3 = demo.camera_rig.forward().cross(Vector3.UP)
	var target_yaw := atan2(wanted.x,wanted.z)
	var initial_error := absf(angle_difference(actor.visual.rotation.y,target_yaw))
	var max_error := initial_error
	var previous_yaw := actor.visual.rotation.y
	var peak_yaw_step := 0.0
	for i in 240:
		await physics_frame
		max_error = maxf(max_error,absf(angle_difference(actor.visual.rotation.y,target_yaw)))
		peak_yaw_step = maxf(peak_yaw_step,absf(angle_difference(previous_yaw,actor.visual.rotation.y)))
		previous_yaw = actor.visual.rotation.y
	check("redirect_during_turn_settles",actor.state==&"Move" and actor.visual.basis.z.dot(actor._move_input.normalized())>.999,actor.state)
	check("redirect_does_not_finish_wrong_pivot",max_error-initial_error<deg_to_rad(15),rad_to_deg(max_error-initial_error))
	check("redirect_does_not_snap_yaw",peak_yaw_step<=actor.config.pivot_angular_speed/60+.001,rad_to_deg(peak_yaw_step))
	await reset()
	Input.action_press("move_forward")
	Input.action_press("move_back")
	await frames(90)
	check("opposite_keys_cancel",actor.state==&"Idle" and actor.actual_velocity.length()<.01)
	await reset()
	Input.action_press("move_forward")
	Input.action_press("jog")
	await frames(45)
	Input.action_release("jog")
	await frames(120)
	check("shift_released_during_start",actor.state==&"Move" and actor.dominant_clip==&"Walk",actor.dominant_clip)
	await reset()
	var camera_yaw: float = demo.camera_rig.yaw
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(30,0)
	demo.camera_rig._unhandled_input(motion)
	check("camera_requires_right_drag",is_equal_approx(camera_yaw,demo.camera_rig.yaw))
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_RIGHT
	button.pressed = true
	demo.camera_rig._unhandled_input(button)
	demo.camera_rig._unhandled_input(motion)
	button.pressed = false
	demo.camera_rig._unhandled_input(button)
	Input.action_press("move_forward")
	await frames(360)
	check("camera_rotated_input_settles",actor.state==&"Move" and actor.visual.basis.z.dot(actor._move_input.normalized())>.999,actor.state)
	# Reset should restore the same camera and deterministic first action.
	demo.camera_rig.distance = 7
	await reset()
	check("reset_restores_camera",is_equal_approx(demo.camera_rig.distance,4.8),demo.camera_rig.distance)
	Input.action_press("move_forward")
	await frames(2)
	check("reset_first_step_deterministic",actor.state==&"StartWalkL",actor.state)
	release()
	# Exercise the real course boundary, which previously fell into auto-reset.
	var course := Node3D.new()
	course.set_script(load("res://demo/stage.gd"))
	root.add_child(course)
	actor.teleport(Vector3(-15,.025,5))
	actor.visual.rotation.y = -PI/2
	demo.camera_rig.yaw = 0
	Input.action_press("move_left")
	await frames(300)
	check("long_hold_at_demo_edge_stops",actor.position.x> -15.65 and actor.position.x< -15 and actor.state==&"Idle" and actor.actual_velocity.length()<.01,actor.position)
	release()
	var report := {"status":"pass" if failures.is_empty() else "fail","failures":failures,"checks":checks,
		"engine":Engine.get_version_info().string,"method":"Headless real InputMap replay at 60 Hz; empty floor, no visual judgement.",
		"asset_sha256":FileAccess.get_sha256("res://addons/godot_100style/assets/gray_humanoid.glb"),
		"controller_sha256":FileAccess.get_sha256("res://addons/godot_100style/character.gd"),
		"input_sha256":FileAccess.get_sha256("res://demo/player_input.gd"),"camera_sha256":FileAccess.get_sha256("res://demo/orbit_camera.gd")}
	var file := FileAccess.open("res://reports/interaction_validation.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t")+"\n")
	print("INTERACTION ",report.status," ",failures)
	quit(0 if failures.is_empty() else 1)
