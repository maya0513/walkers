extends Node3D
## Simple, measured test course, also reused by the regression suite.


func _ready() -> void:
	_build()

func _build() -> void:
	var ground := box("Ground", Vector3(32, 0.3, 32), Vector3(0, -0.15, -3), Color("7c878f"))
	var grid := ShaderMaterial.new()
	grid.shader = preload("res://demo/grid.gdshader")
	ground.get_child(0).material_override = grid
	var ramp := box("Slope20", Vector3(2.5, 0.3, 5), Vector3(-4, 0.714, -6), Color("3d5260"))
	ramp.rotation.x = deg_to_rad(20)
	box("SlopeLanding", Vector3(2.5, 1.71, 1.8), Vector3(-4, 0.855, -9.15), Color("3d5260"))
	for i in 8:
		var h := (i+1)*0.2
		box("Step%d" % i, Vector3(2.5, h, 0.3), Vector3(3.8, h*0.5, -3-i*0.3), Color("45515e"))
	box("StairLanding", Vector3(2.5, 1.6, 1.8), Vector3(3.8, 0.8, -6), Color("45515e"))
	box("SmallStep", Vector3(1.5, 0.15, 1.5), Vector3(0, 0.075, -5), Color("5a646d"))
	box("HighObstacle", Vector3(1.4, 0.45, 1.4), Vector3(4.2, 0.225, 1.3), Color("9b7153"))
	box("Wall", Vector3(7, 2.2, 0.3), Vector3(0, 1.1, -12), Color("727d86"))
	# Long held input should meet a wall, not fall into a reset-and-turn loop.
	for z: float in [-18.9,12.9]:
		box("BoundaryZ"+str(z),Vector3(32,.8,.2),Vector3(0,.4,z),Color("596773"))
	for x: float in [-15.9,15.9]:
		box("BoundaryX"+str(x),Vector3(.2,.8,32),Vector3(x,.4,-3),Color("596773"))
	label("20° SLOPE", Vector3(-4, 0.04, -2.5))
	label("20 cm STAIRS", Vector3(3.8, 0.04, -1.8))
	label("15 cm STEP", Vector3(0, 0.04, -3.8))
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("b9c1c7")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("d4e1ec")
	env.environment.ambient_light_energy = 0.35
	add_child(env)
	var key := DirectionalLight3D.new()
	key.name = "KeyLight"
	key.rotation_degrees = Vector3(-48, -38, 0)
	key.light_energy = 0.85
	key.shadow_enabled = true
	key.directional_shadow_max_distance = 35
	add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-25, 135, 0)
	fill.light_color = Color("b8ccdf")
	fill.light_energy = 0.28
	add_child(fill)

func box(node_name: String, size: Vector3, pos: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = node_name
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	var mesh := MeshInstance3D.new()
	mesh.mesh = BoxMesh.new()
	mesh.mesh.size = size
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.85
	mesh.material_override = mat
	body.add_child(mesh)
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	collider.shape.size = size
	body.add_child(collider)
	add_child(body)
	return body

func label(text: String, pos: Vector3) -> void:
	var node := Label3D.new()
	node.text = text
	node.position = pos
	node.rotation_degrees.x = -90
	node.font_size = 38
	node.pixel_size = 0.004
	node.modulate = Color("97b6c7")
	node.outline_size = 0
	add_child(node)
