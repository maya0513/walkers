extends SceneTree
## Render the delivered GLB; GIF encoding uses ffmpeg afterwards.
const VIEWS := {"front":Vector3(0,1,4), "side":Vector3(4,1,0), "three_quarter":Vector3(3,1,4)}
const CLIPS := ["Idle","Walk","Jog","StartWalkL","StartWalkR","StopWalkL","StopWalkR","StartJogL","StartJogR","StopJogL","StopJogR","Turn90L","Turn90R","Turn180L","Turn180R"]
var viewport: SubViewport
var player: AnimationPlayer
var sk: Skeleton3D
var camera: Camera3D
var label: Label
var root_bone: int
var source_mode := false
var selection: Dictionary
func _initialize() -> void:
	set_physics_interpolation_enabled(false)
	call_deferred("render_all")
func pose(name: String, time: float) -> Image:
	player.play(name)
	sk.reset_bone_poses()
	player.seek(time,true)
	sk.set_bone_pose_position(root_bone,sk.get_bone_rest(root_bone).origin)
	if not name.begins_with("Turn"):
		sk.set_bone_pose_rotation(root_bone,sk.get_bone_rest(root_bone).basis.get_rotation_quaternion())
	elif source_mode:
		# The retargeting intermediate stores captured yaw separately. Show
		# the original turn direction here, before the final left/right mirror.
		var spec: Dictionary = selection[name]
		var rows: Array = spec.root_samples_m_rad
		var f: float = clampf(time/float(spec.length_s)*(rows.size()-1),0,rows.size()-1)
		var i := floori(f)
		var yaw := lerpf(float(rows[i][3]),float(rows[mini(i+1,rows.size()-1)][3]),f-i)
		if spec.mirror_input:
			yaw = -yaw
		sk.set_bone_pose_rotation(root_bone,Quaternion(Vector3.UP,yaw))
	await process_frame
	await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()
func render_all() -> void:
	source_mode = "source" in OS.get_cmdline_user_args()
	selection = JSON.parse_string(FileAccess.get_file_as_string("res://source/mocap_selection.json"))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DirAccess.make_dir_recursive_absolute("res://previews/sheets")
	DirAccess.make_dir_recursive_absolute("res://previews/gifs")
	if source_mode:
		DirAccess.make_dir_recursive_absolute("res://reports/source_sheets")
	var metadata: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://addons/godot_100style/assets/motion_data.json"))
	viewport = SubViewport.new()
	viewport.size = Vector2i(320,400)
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var scene := Node3D.new()
	viewport.add_child(scene)
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	state.bake_fps = 60
	var input_path := "res://source/retargeting/retargeted.glb" if source_mode else "res://addons/godot_100style/assets/gray_humanoid.glb"
	assert(doc.append_from_file(input_path,state)==OK)
	var model := doc.generate_scene(state,60.0)
	scene.add_child(model)
	player = model.find_children("*","AnimationPlayer",true,false)[0]
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	sk = model.find_children("*","Skeleton3D",true,false)[0]
	root_bone = sk.find_bone("Root")
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("e4e6e6")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = .30
	scene.add_child(env)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-42,-35,0)
	light.light_energy = .55
	light.shadow_enabled = true
	scene.add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-25,135,0)
	fill.light_energy = .20
	scene.add_child(fill)
	var floor_mesh := MeshInstance3D.new()
	floor_mesh.mesh = PlaneMesh.new()
	floor_mesh.mesh.size = Vector2(20,20)
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("c8cdcf")
	floor_mesh.material_override = material
	scene.add_child(floor_mesh)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 2.18
	scene.add_child(camera)
	label = Label.new()
	label.position = Vector2(8,7)
	label.add_theme_font_size_override("font_size",13)
	label.add_theme_color_override("font_color",Color("354047"))
	viewport.add_child(label)
	await process_frame
	var inventory := {"fps":25,"pose_count":17,"clips":{},"size":[320,400],"root_display":"Horizontal translation removed; turns retain captured yaw"}
	if source_mode:
		inventory["source_asset_sha256"] = FileAccess.get_sha256(input_path)
		inventory["final_asset_sha256"] = FileAccess.get_sha256("res://addons/godot_100style/assets/gray_humanoid.glb")
		inventory["stage"] = "Retargeted capture before final mirroring, endpoint blending and floor bake; source turn direction restored."
	for clip: String in CLIPS:
		if not player.has_animation(clip):
			continue
		var length: float = player.get_animation(clip).length if source_mode else metadata.clips[clip].length
		inventory.clips[clip] = {"duration":length,"loop":metadata.clips[clip].loop,"views":{}}
		if source_mode and clip == "Turn180L":
			inventory.clips[clip]["comparison_scope"] = "Independent captured half turn, retaining its original duration."
		player.get_animation(clip).loop_mode = Animation.LOOP_NONE
		for view: String in VIEWS:
			camera.position = VIEWS[view]
			camera.look_at(Vector3(0,.93,0))
			var strip := Image.create(192*17,300,false,Image.FORMAT_RGBA8)
			label.position.x = 38
			for i in 17:
				label.text = "%s%s  %d%%  %.2fs" % ["src " if source_mode else "",clip,roundi(i*100.0/16),length*i/16]
				var picture: Image = await pose(clip,length*i/16)
				picture.resize(240,300,Image.INTERPOLATE_LANCZOS)
				strip.blit_rect(picture,Rect2i(24,0,192,300),Vector2i(i*192,0))
			var sheet := "sheets/%s_%s.png" % [clip,view]
			strip.save_png(("res://reports/source_sheets/"+sheet.get_file()) if source_mode else "res://previews/"+sheet)
			var frame_dir := ".cache/preview_frames/%s_%s" % [clip,view]
			DirAccess.make_dir_recursive_absolute("res://"+frame_dir)
			# Dense source frames keep 0.5x playback smooth. GIFs are encoded at
			# 25 fps; regular one-shots need only their normal-rate samples.
			var count := maxi(2,roundi(length*(60 if clip in ["Walk","Jog"] else 25)))
			label.position.x = 8
			var to_render := 0 if source_mode or "sheets" in OS.get_cmdline_user_args() else count
			if to_render > 0:
				for old: String in DirAccess.get_files_at("res://"+frame_dir):
					if old.ends_with(".png"):
						DirAccess.remove_absolute("res://"+frame_dir+"/"+old)
			for i in to_render:
				label.text = "%s   %.2fs" % [clip,length*i/count]
				var picture: Image = await pose(clip,length*i/count)
				picture.save_png("res://%s/%04d.png" % [frame_dir,i])
			if source_mode:
				var source_sheet := "source_sheets/"+sheet.get_file()
				inventory.clips[clip].views[view] = {"sheet":source_sheet,"sha256":FileAccess.get_sha256("res://reports/"+source_sheet),"poses":17}
			else:
				inventory.clips[clip].views[view] = {"sheet":sheet,"gif":"gifs/%s_%s.gif" % [clip,view],"frames":count,"source_sample_rate":count/length,"frame_dir":frame_dir}
			print("PREVIEW ",clip," ",view)
	var file := FileAccess.open("res://reports/source_inventory.json" if source_mode else "res://previews/inventory.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(inventory,"\t")+"\n")
	quit()
