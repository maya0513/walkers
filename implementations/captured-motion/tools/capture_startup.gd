extends SceneTree
func _initialize() -> void:
	call_deferred("capture")
func capture() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var scene: Node3D = load("res://demo/main.tscn").instantiate()
	root.add_child(scene)
	for i in 15:
		await physics_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://previews/demo.png")
	quit()
