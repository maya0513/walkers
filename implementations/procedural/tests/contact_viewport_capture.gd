extends SceneTree
## Explicit visual QA only. Run with --fixed-fps 60 and -- --feet or --stairs.
## Captures actual OpenGL frames; never instantiated by the normal demo.
var stage: Node3D
var actor: HumanoidMotor
var camera: Camera3D
var tick := 0
var last_render_tick := -1
var captured := {"Walk":0,"Jog":0}
var records: Array[Dictionary] = []
var output := "res://reports/captures/contact_feet"
var initialized := false
var terrain := false
var probe := false
var view := "side"
var whole_body := false
var walk_end := 216
var jog_start := 277
var capture_end := 360
var output_override := ""
var input_hashes: Dictionary = {}

func _initialize() -> void:
	_start.call_deferred()

func _start() -> void:
	input_hashes = _source_hashes()
	terrain = "--stairs" in OS.get_cmdline_user_args()
	probe = "--probe" in OS.get_cmdline_user_args()
	whole_body = "--whole" in OS.get_cmdline_user_args()
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--view="):
			view = argument.get_slice("=", 1)
		elif argument.begins_with("--output="):
			output_override = argument.trim_prefix("--output=")
	if not view in ["side", "front", "three_quarter"]:
		push_error("Unknown capture view: " + view)
		quit(1)
		return
	if not terrain and not "--feet" in OS.get_cmdline_user_args() and not probe:
		push_error("Choose explicit --feet or --stairs capture mode")
		quit(1)
		return
	if terrain:
		output = "res://reports/captures/contact_stairs"
		captured = {"Stairs":0}
	Engine.physics_ticks_per_second = 60
	Engine.max_fps = 60
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	root.size = Vector2i(960,600)
	stage = load("res://demo/main.tscn").instantiate()
	root.add_child(stage)
	stage.adapter.set_physics_process(false)
	stage.camera_rig.set_process(false)
	actor = stage.player
	if not terrain:
		for child: Node in stage.get_children():
			if child is StaticBody3D and child.name != &"Ground":
				for visual: Node in child.get_children():
					if visual is GeometryInstance3D:
						visual.visible = false
		var cycles := 1 if probe else 2
		walk_end = 90 + ceili(float(actor.animator.metadata.clips.Walk.duration) * 60.0 * cycles)
		jog_start = walk_end + 61
		capture_end = jog_start - 1 + ceili(float(actor.animator.metadata.clips.Jog.duration) * 60.0 * cycles)
	if probe:
		output = "/tmp/walkers-grounded-" + view + ("-whole" if whole_body else "-feet")
	if not output_override.is_empty():
		output = output_override
	actor.reset_at(Vector3(6.25,.005,-.3) if terrain else Vector3(12,.005,5), PI*.25 if terrain else 0)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.15 if whole_body else 1.15 if terrain else .85
	camera.current = true
	root.add_child(camera)
	DirAccess.make_dir_recursive_absolute(output)
	if probe:
		# A new authored cycle can be shorter than the previous probe. Avoid
		# leaving an old trailing pose beside the current manifest's samples.
		var directory := DirAccess.open(output)
		for filename: String in directory.get_files():
			if filename.ends_with(".png") and (filename.begins_with("Walk_") or filename.begins_with("Jog_")):
				directory.remove(filename)
	initialized = true

func _physics_process(_delta: float) -> bool:
	if initialized:
		tick += 1
		if terrain:
			actor.set_move_intent(Vector3(-1,0,-1).normalized() if tick <= 180 else Vector3(1,0,1).normalized(), 0.0 if tick > 180 and tick <= 220 else 1.4)
		else:
			actor.set_move_intent(Vector3.FORWARD, 1.4 if tick <= walk_end else 2.8)
	return false

func _process(_delta: float) -> bool:
	if not initialized:
		return false
	var target := actor.get_display_position() + Vector3.UP * (.9 if whole_body else .5 if terrain else .35)
	var camera_offset := Vector3(0,.12,-3) if view == "front" else Vector3(2.5,.15,-2.5) if view == "three_quarter" else Vector3(3,.15,.7) if terrain else Vector3(3,.12,.025)
	camera.global_position = target + camera_offset
	camera.look_at(target,Vector3.UP)
	var gait := "Stairs" if terrain and tick > 0 else "Walk" if tick >= 91 and tick <= walk_end else "Jog" if tick >= jog_start and tick <= capture_end else ""
	if probe and tick % 5 != 0 and tick != capture_end:
		gait = ""
	if not gait.is_empty() and tick != last_render_tick:
		last_render_tick = tick
		captured[gait] += 1
		var path := output + "/%s_%04d.png" % [gait,captured[gait]]
		var row := {"gait":gait,"time_seconds":tick/60.0,"phase":actor.pose_recorder.final_phase,"file":path,
			"state":String(actor.pose_recorder.final_state)}
		records.append(row)
		var finish := tick >= (300 if terrain else capture_end)
		_capture.call_deferred(path, row, finish)
		if finish:
			initialized = false
	return false

func _source_hashes() -> Dictionary:
	var paths: Array[String] = ["source/character.blend","project.godot","demo/main.tscn","demo/stage.gd",
		"addons/walkers/assets/humanoid.glb","addons/walkers/assets/motions.json",
		"addons/walkers/assets/sole_samples.json","tests/contact_viewport_capture.gd"]
	for filename: String in DirAccess.get_files_at("res://addons/walkers"):
		if filename.get_extension() in ["gd","tres","tscn"]:
			paths.append("addons/walkers/"+filename)
	var hashes := {}
	for source: String in paths:
		hashes[source] = FileAccess.get_sha256("res://"+source) if FileAccess.file_exists("res://"+source) else "absent"
	return hashes

func _capture(path: String, row: Dictionary, finish: bool) -> void:
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	row["sha256"] = FileAccess.get_sha256(path)
	if not finish:
		return
	var inputs_unchanged := input_hashes == _source_hashes()
	var report := {"source":"Actual Godot viewport", "godot":Engine.get_version_info().string,
		"status":"captured_for_review" if inputs_unchanged else "fail_changed_inputs","source_inputs_unchanged":inputs_unchanged,
		"fps":60,"physics_hz":60,"size":[960,600], "mode":"stairs_side_release_reverse" if terrain else "steady_gait_feet",
		"terrain_visuals":"full_stage" if terrain else "ground_only; other collision bodies remain unchanged",
		"camera":{"projection":"orthographic", "size":camera.size,"view":view,
			"target_height_m":.9 if whole_body else .5 if terrain else .35},
		"sample_interval_ticks":5 if probe else 1,
		"sequence":"Diagonal right-side stair rub: 0–3s; release: 3–3.667s; reverse and depart: 3.667–5s." if terrain else "Walk: settle 1.5s; Jog: settle 1s. Capture %d full authored cycles per gait." % (1 if probe else 2),
		"sha256":input_hashes,"captured":captured,"frames":records}
	var destination := "res://reports/runtime_stairs_capture.json" if terrain else "res://reports/runtime_feet_capture.json"
	if probe or not output_override.is_empty():
		destination = output + "/manifest.json"
	var file := FileAccess.open(destination,FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t"))
	print("CONTACT_VIEWPORT_CAPTURED ",captured)
	if not inputs_unchanged:
		push_error("Capture inputs changed during rendering; record a stable snapshot again")
	quit(0 if inputs_unchanged else 1)
