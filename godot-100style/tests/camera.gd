extends SceneTree
## Render/physics cadence regression. Run at several --fixed-fps values.
var demo: Node3D
var actor: Godot100StyleCharacter
var rig: Node3D
var checks := {}
var failures: Array[String] = []
var samples: Array[Vector3] = []
var frame_seconds := 0.0
signal after_nodes

func sample_after_nodes() -> void:
	after_nodes.emit()

func _initialize() -> void:
	call_deferred("run")

func check(name: String, ok: bool, details: Variant = null) -> void:
	checks[name] = {"pass":ok,"details":details}
	if not ok: failures.append(name)
	print("PASS " if ok else "FAIL ",name," ",details)

func presented(node: Node3D) -> Transform3D:
	return node.get_global_transform_interpolated() if node.is_physics_interpolated_and_enabled() else node.global_transform

func render_frames(seconds: float, record := false) -> void:
	for i in roundi(seconds/frame_seconds):
		await process_frame
		# SceneTree.process_frame precedes node callbacks; sample after them.
		if DisplayServer.get_name() == "headless":
			call_deferred("sample_after_nodes")
			await after_nodes
		else:
			await RenderingServer.frame_post_draw
		# Keep Godot's client-side interpolation pumps alive during warm-up as
		# well. Starting them only on the first measured frame can compare a
		# current transform against an interpolated one for that single sample.
		var target := presented(actor.visual).origin+Vector3.UP*.95
		var relative := presented(rig.camera).affine_inverse()*target
		if record: samples.append(relative)

func check_tracking(name: String) -> void:
	var maximum := 0.0
	var rms := 0.0
	for i in range(2,samples.size()):
		var change := (samples[i]-2*samples[i-1]+samples[i-2]).length()
		maximum = maxf(maximum,change)
		rms += change*change
	rms = sqrt(rms/maxi(1,samples.size()-2))
	check(name,maximum<.001,{"max_frame_second_difference_m":maximum,"rms_m":rms,"samples":samples.size()})

func wheel(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	rig._unhandled_input(event)

func run() -> void:
	var fps := 144
	var args := OS.get_cmdline_user_args()
	if not args.is_empty(): fps = int(args[0])
	frame_seconds = 1.0/fps
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	demo = load("res://demo/main.tscn").instantiate()
	root.add_child(demo)
	actor = demo.actor
	rig = demo.camera_rig
	# Long, obstacle-free run isolates camera timing from animation and terrain.
	actor.teleport(Vector3(9,.025,0))
	rig.yaw = PI
	actor.visual.rotation.y = 0
	rig.snap_to_actor()
	Input.action_press("move_forward")
	await render_frames(2.5)
	await render_frames(2.0,true)
	check_tracking("flat_tracking_no_tick_judder")
	Input.action_press("jog")
	await render_frames(.8)
	samples.clear()
	await render_frames(1.5,true)
	check_tracking("jog_tracking_no_tick_judder")
	check("physics_interpolation_enabled",is_physics_interpolation_enabled())
	Input.action_release("move_forward")
	Input.action_release("jog")
	await render_frames(2)
	# No sweep across the level when resetting during an interpolated frame.
	demo.reset()
	var target := actor.visual.global_position+Vector3.UP*.95
	check("reset_camera_target_immediate",rig.global_position.distance_to(target)<.001,rig.global_position.distance_to(target))
	# Resets are propagated by SceneTree before drawing the next frame.
	await render_frames(frame_seconds)
	var displayed_actor := presented(actor).origin
	# The first floor snap legitimately interpolates within the 25 mm spawn
	# clearance. The previous position several metres away must never survive.
	check("reset_actor_interpolation",Vector2(displayed_actor.x,displayed_actor.z).length()<.001 and displayed_actor.y>=-.001 and displayed_actor.y<=.026,displayed_actor)
	check("reset_camera_interpolation",presented(rig.camera).origin.distance_to(rig.camera.global_position)<.01,presented(rig.camera).origin.distance_to(rig.camera.global_position))
	await render_frames(.1)
	# The native arm must prevent clipping and recover without a multi-metre zoom.
	actor.teleport(Vector3(9,.025,0))
	rig.yaw = 0
	rig.pitch = 0
	rig.snap_to_actor()
	var wall: StaticBody3D = demo.stage.box("CameraTestWall",Vector3(4,3,.2),Vector3(9,1.5,2),Color.GRAY)
	await render_frames(.5)
	var previous_length: float = rig.camera.global_position.distance_to(rig.global_position)
	check("camera_wall_blocks_boom",previous_length<1.9 and previous_length>1.4,previous_length)
	var max_unsafe := 0.0
	for i in 120:
		rig.yaw = .9*sin(i*TAU/120)
		await physics_frame
		max_unsafe = maxf(max_unsafe,rig.camera.global_position.distance_to(rig.global_position)-rig.arm.get_hit_length())
	check("orbit_stays_inside_collision_limit",max_unsafe<.001,max_unsafe)
	rig.yaw = 0
	await render_frames(.3)
	previous_length = rig.camera.global_position.distance_to(rig.global_position)
	wall.position.x += 20
	var peak_extension := 0.0
	for i in 120:
		await physics_frame
		var length: float = rig.camera.global_position.distance_to(rig.global_position)
		peak_extension = maxf(peak_extension,length-previous_length)
		previous_length = length
	check("camera_wall_exit_no_zoom_jump",peak_extension<=.18,peak_extension)
	check("camera_wall_exit_recovers",absf(previous_length-rig.distance)<.02,previous_length)
	wall.queue_free()
	for i in 30: wheel(MOUSE_BUTTON_WHEEL_UP)
	await render_frames(1)
	check("zoom_minimum",is_equal_approx(rig.distance,1.2) and absf(rig.camera.global_position.distance_to(rig.global_position)-1.2)<.02)
	for i in 30: wheel(MOUSE_BUTTON_WHEEL_DOWN)
	await render_frames(2)
	check("zoom_maximum",is_equal_approx(rig.distance,8) and absf(rig.camera.global_position.distance_to(rig.global_position)-8)<.02)
	rig.distance = 4.8
	# Use the real stair course and the public movement API.
	for node: Node in demo.get_children():
		if node.get_script()==load("res://demo/player_input.gd"):
			node.set_physics_process(false)
	actor.teleport(Vector3(3.8,.025,-2.1))
	actor.visual.rotation.y = PI
	rig.snap_to_actor()
	var max_camera_rise := 0.0
	var max_step := 0.0
	var target_error := 0.0
	var previous_body: Vector3 = actor.global_position
	var previous_camera: Vector3 = rig.global_position
	for i in 320:
		actor.set_move_input(Vector3.FORWARD)
		await physics_frame
		var expected: Vector3 = previous_camera.lerp(actor.visual.global_position+Vector3.UP*.95,1-exp(-12.0/60))
		target_error = maxf(target_error,expected.distance_to(rig.global_position))
		max_step = maxf(max_step,actor.position.y-previous_body.y)
		max_camera_rise = maxf(max_camera_rise,rig.position.y-previous_camera.y)
		previous_body = actor.global_position
		previous_camera = rig.global_position
	check("stairs_actually_climbed",max_step>.15 and actor.position.y>1.5,{"step_m":max_step,"final_height_m":actor.position.y})
	check("camera_tracks_smoothed_body",target_error<.0001,target_error)
	check("stairs_camera_vertical_step_bounded",max_camera_rise<=.031,max_camera_rise)
	var report := {"status":"pass" if failures.is_empty() else "fail","fps":fps,"physics_hz":Engine.physics_ticks_per_second,
		"renderer":RenderingServer.get_current_rendering_method(),"failures":failures,"checks":checks,
		"camera_sha256":FileAccess.get_sha256("res://demo/orbit_camera.gd"),"controller_sha256":FileAccess.get_sha256("res://addons/godot_100style/character.gd")}
	report["display"] = DisplayServer.get_name()
	report["test_sha256"] = FileAccess.get_sha256("res://tests/camera.gd")
	report["asset_sha256"] = FileAccess.get_sha256("res://addons/godot_100style/assets/gray_humanoid.glb")
	report["grounding_sha256"] = FileAccess.get_sha256("res://addons/godot_100style/foot_targets.gd")
	report["project_sha256"] = FileAccess.get_sha256("res://project.godot")
	report["scope"] = "Native interpolated transforms; camera-relative body reference, collision, terrain and reset. Frame second differences measure tick judder, not total animation motion or GPU stalls."
	var file := FileAccess.open("res://reports/camera_%d_%s_validation.json"%[fps,"headless" if DisplayServer.get_name()=="headless" else "rendered"],FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t")+"\n")
	quit(0 if failures.is_empty() else 1)
