extends SceneTree
## Record the actual demo through its public movement API, at 30 rendered fps.
var scene: Node3D
var actor: Godot100StyleCharacter
var caption: Label
var samples: Array = []
var elapsed := 0.0
var input_adapter: Node
var using_keys := false
func _initialize() -> void:
	call_deferred("record")
func frames(seconds: float, direction := Vector3.ZERO, jog := false) -> void:
	for i in roundi(seconds*30):
		if not using_keys:
			actor.set_move_input(direction,jog)
		await process_frame
		elapsed += 1./30
		samples.append({"time":elapsed,"state":String(actor.state),"clip":String(actor.dominant_clip),
			"position":[actor.position.x,actor.position.y,actor.position.z],
			"speed":Vector2(actor.actual_velocity.x,actor.actual_velocity.z).length(),"grounded":actor.grounded})
func key_frames(seconds: float, keys: Array[String] = []) -> void:
	using_keys = true
	input_adapter.set_physics_process(true)
	for key: String in ["move_left","move_right","move_forward","move_back","jog"]:
		Input.action_release(key)
	for key: String in keys:
		Input.action_press(key)
	await frames(seconds)
	for key: String in keys:
		Input.action_release(key)
	input_adapter.set_physics_process(false)
	using_keys = false
func shot(title: String, position: Vector3, facing := Vector3(0,0,1), yaw: float = PI/2) -> void:
	actor.teleport(position)
	actor.visual.rotation.y = atan2(facing.x,facing.z)
	scene.camera_rig.yaw = yaw
	scene.camera_rig.pitch = .13
	scene.camera_rig.distance = 4.6
	scene.camera_rig.snap_to_actor()
	caption.text = title
	print("SHOT ",title," t=",elapsed)
func record() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	scene = load("res://demo/main.tscn").instantiate()
	root.add_child(scene)
	actor = scene.actor
	for node: Node in scene.get_children():
		if node.get_script() == load("res://demo/player_input.gd"):
			input_adapter = node
			node.set_physics_process(false)
			node.set_process_unhandled_input(false)
	scene.camera_rig.set_process_unhandled_input(false)
	var canvas := CanvasLayer.new()
	root.add_child(canvas)
	caption = Label.new()
	caption.position = Vector2(24,24)
	caption.add_theme_font_size_override("font_size",21)
	caption.add_theme_color_override("font_color",Color.WHITE)
	canvas.add_child(caption)
	var credit := Label.new()
	credit.position = Vector2(24,58)
	credit.add_theme_font_size_override("font_size",12)
	credit.text = "100STYLE / Ian Mason, Sebastian Starke, Taku Komura (CC BY 4.0)  |  MPFB (CC0)"
	canvas.add_child(credit)
	await frames(.2)
	# This first section is also the short runtime GIF.
	shot("01  Short taps / D / Shift / Stop",Vector3(8,.02,-8),Vector3(-1,0,0))
	await frames(.4)
	await key_frames(.1,["move_left"])
	await key_frames(.3)
	await key_frames(.2,["move_left"])
	await key_frames(.4)
	await key_frames(2.0,["move_right"])
	await key_frames(1.8,["move_right","jog"])
	await key_frames(1.4)
	caption.text = "02  A / Footstep turn / Stop"
	await key_frames(3.6,["move_left"])
	await key_frames(1.8)
	shot("03  20 cm stairs / Up",Vector3(3.8,.02,-2.1),Vector3(0,0,-1))
	await frames(.3)
	await frames(4.6,Vector3(0,0,-1))
	await frames(1.4)
	caption.text = "04  20 cm stairs / Down"
	await frames(6.4,Vector3(0,0,1))
	await frames(1.5)
	shot("05  20 degree slope / Up",Vector3(-4,.02,-2.8),Vector3(0,0,-1))
	await frames(.3)
	await frames(7.0,Vector3(0,0,-1))
	await frames(1.5)
	caption.text = "06  20 degree slope / Down"
	await frames(8.5,Vector3(0,0,1))
	await frames(1.5)
	var file := FileAccess.open("res://reports/runtime_recording.json",FileAccess.WRITE)
	file.store_string(JSON.stringify({"fps":30,"duration_s":elapsed,"samples":samples},"\t")+"\n")
	quit()
