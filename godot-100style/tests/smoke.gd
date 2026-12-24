extends SceneTree
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var scene: Node3D = load("res://demo/main.tscn").instantiate()
	root.add_child(scene)
	for i in 30:
		await physics_frame
	var actor: Godot100StyleCharacter = scene.actor
	print("START ",actor.state," ROOT=",actor.animation_tree.root_motion_track," SPEED=",actor.walk_speed,"/",actor.jog_speed)
	Input.action_press("move_forward")
	for i in 240:
		await physics_frame
		if i%30==0:
			print("TICK ",i," ",actor.state," pos=",actor.position," speed=",actor.actual_velocity," root=",actor.animation_tree.get_root_motion_position())
	Input.action_release("move_forward")
	for i in 120:
		await physics_frame
	print("STOP ",actor.state," ",actor.position)
	quit()
