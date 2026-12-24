extends Node3D
var actor: Godot100StyleCharacter
var camera_rig: Node3D
var stage: Node3D
var help_panel: PanelContainer
var status: Label
func _ready() -> void:
	stage = Node3D.new()
	stage.set_script(preload("res://demo/stage.gd"))
	add_child(stage)
	actor = preload("res://addons/godot_100style/gray_humanoid.tscn").instantiate()
	actor.position = Vector3(0, .025, 0)
	add_child(actor)
	camera_rig = Node3D.new()
	camera_rig.set_script(preload("res://demo/orbit_camera.gd"))
	camera_rig.actor = actor
	add_child(camera_rig)
	actor.visual.rotation.y = camera_rig.yaw+PI
	actor.reset_physics_interpolation()
	camera_rig.snap_to_actor()
	var input := Node.new()
	input.set_script(preload("res://demo/player_input.gd"))
	input.actor = actor
	input.camera_rig = camera_rig
	input.process_physics_priority = -10
	add_child(input)
	input.reset_requested.connect(reset)
	input.help_requested.connect(func(): help_panel.visible = not help_panel.visible)
	var canvas := CanvasLayer.new()
	add_child(canvas)
	var ui := Control.new()
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.add_child(ui)
	var font := SystemFont.new()
	font.font_names = PackedStringArray(["Noto Sans CJK JP", "Noto Sans"])
	var hint := Label.new()
	hint.text = "WASD / 矢印  移動    Shift  ジョグ    右ドラッグ  視点    ホイール  距離    R  リセット    F1  説明"
	hint.add_theme_font_override("font", font)
	hint.add_theme_font_size_override("font_size", 14)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	hint.position = Vector2(24, -38)
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(hint)
	help_panel = PanelContainer.new()
	help_panel.position = Vector2(24, 24)
	help_panel.visible = false
	help_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(help_panel)
	var label := Label.new()
	label.add_theme_font_override("font", font)
	label.text = "移動方向に身体を向けて歩きます。Shiftを押すとジョギングします。\n右ドラッグでカメラを回し、ホイールで距離を変えられます。坂と階段は奥にあります。\n\nMotion: The 100STYLE Dataset — Ian Mason, Sebastian Starke, Taku Komura (CC BY 4.0)\nhttps://www.ianxmason.com/100style/  /  https://creativecommons.org/licenses/by/4.0/\n加工: 人体へのリターゲット、鏡像化、接続、Root分離、足高調整、60fpsベイク。\nModel: MakeHuman / MPFB (CC0)  /  Relaxed fingers: Quaternius (CC0)"
	help_panel.add_child(label)
	status = Label.new()
	status.position = Vector2(24, 220)
	status.add_theme_font_override("font", font)
	status.visible = false
	ui.add_child(status)
func _physics_process(_delta: float) -> void:
	if actor.position.y < -8:
		reset()
	status.visible = help_panel.visible
	status.text = "%s   %.2f m/s" % [actor.dominant_clip, Vector2(actor.actual_velocity.x, actor.actual_velocity.z).length()]
func reset() -> void:
	actor.teleport(Vector3(0,.025,0))
	camera_rig.yaw = .35
	camera_rig.pitch = .16
	camera_rig.distance = 4.8
	actor.visual.rotation.y = camera_rig.yaw+PI
	actor.reset_physics_interpolation()
	camera_rig.snap_to_actor()
