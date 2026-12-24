extends SceneTree
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var floor := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = BoxShape3D.new()
	collision.shape.size = Vector3(30,.2,30)
	floor.position.y = -.1
	floor.add_child(collision)
	root.add_child(floor)
	var actor: Godot100StyleCharacter = load("res://addons/godot_100style/gray_humanoid.tscn").instantiate()
	actor.position = Vector3(0,.02,0)
	root.add_child(actor)
	for i in 30:await physics_frame
	assert(actor.state == &"Idle")
	for i in 240:
		actor.set_move_input(Vector3(0,0,1))
		await physics_frame
	assert(actor.position.z>2.0)
	var walked := actor.position.z
	for i in 180:
		actor.set_move_input(Vector3(0,0,1),true)
		await physics_frame
	assert(actor.position.z-walked>3.5)
	for i in 140:
		actor.set_move_input(Vector3.ZERO)
		await physics_frame
	assert(actor.state==&"Idle" and actor.grounded)
	assert(actor.motion_data.clips.size()==15)
	var report := {"status":"pass","engine":Engine.get_version_info().string,"only_copied_directory":"addons/godot_100style","clips":actor.motion_data.clips.keys(),"walk_distance_m":walked,"jog_distance_m":actor.position.z-walked,"returns_to_idle":true,"root_motion_track":String(actor.animation_tree.root_motion_track)}
	var file := FileAccess.open("res://portable_result.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t")+"\n")
	print("PORTABLE PASS")
	quit()
