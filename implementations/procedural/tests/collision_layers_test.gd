extends SceneTree
## Standard CharacterBody collision masks must also drive every grounding query.
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var scene := Node3D.new()
	root.add_child(scene)
	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(30,.2,30)
	collider.shape = shape
	floor_body.position.y = -.1
	floor_body.add_child(collider)
	scene.add_child(floor_body)
	var actor: HumanoidMotor = load("res://addons/walkers/character.tscn").instantiate()
	scene.add_child(actor)
	var events := [0]
	actor.footstep.connect(func(_side: StringName,_point: Vector3,_normal: Vector3) -> void: events[0] += 1)
	var results: Array[Dictionary] = []
	for layer: int in [2,8,128]:
		floor_body.collision_layer = layer
		actor.collision_mask = layer|16
		actor.reset_at(Vector3(0,.005,5),0)
		var before: int = events[0]
		var grounded := 0
		for frame in range(180):
			actor.set_move_intent(Vector3.FORWARD,1.4)
			await physics_frame
			if actor.is_on_floor():
				grounded += 1
		var hit := actor.grounding.ray_floor(actor.global_position+Vector3.UP*.1)
		var speed := Vector2(actor.actual_velocity.x,actor.actual_velocity.z).length()
		var count: int = events[0]-before
		if grounded < 170 or absf(speed-1.4) > .02 or hit.get("collider") != floor_body or count < 2:
			failures.append("Grounding failed on collision layer "+str(layer))
		results.append({"floor_layer":layer,"motor_mask":actor.collision_mask,"grounded_frames":grounded,"speed_mps":speed,"footsteps":count,"ray_hit_correct_floor":hit.get("collider") == floor_body})
	var report := {"status":"pass" if failures.is_empty() else "fail","failures":failures,"cases":results}
	FileAccess.open("res://reports/collision_layers.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
	print("COLLISION_LAYERS ",report)
	quit(0 if failures.is_empty() else 1)
