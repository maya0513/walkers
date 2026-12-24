extends Node
signal reset_requested
signal help_requested
var actor: Godot100StyleCharacter
var camera_rig: Node3D
func clear_input() -> void:
	for action: String in ["move_left","move_right","move_forward","move_back","jog"]:
		Input.action_release(action)
	if is_instance_valid(actor):
		actor.set_move_input(Vector3.ZERO)
func _notification(what: int) -> void:
	if what == MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT:
		clear_input()
func _ready() -> void:
	var bindings := {"move_left":[KEY_A,KEY_LEFT], "move_right":[KEY_D,KEY_RIGHT], "move_forward":[KEY_W,KEY_UP], "move_back":[KEY_S,KEY_DOWN], "jog":[KEY_SHIFT]}
	for action: String in bindings:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
			for key: int in bindings[action]:
				var event := InputEventKey.new()
				event.physical_keycode = key
				InputMap.action_add_event(action, event)
func _physics_process(_delta: float) -> void:
	var v := Input.get_vector("move_left", "move_right", "move_back", "move_forward")
	var forward: Vector3 = camera_rig.forward()
	actor.set_move_input(forward.cross(Vector3.UP)*v.x+forward*v.y, Input.is_action_pressed("jog"))
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_R:
			reset_requested.emit()
		elif event.physical_keycode == KEY_F1:
			help_requested.emit()
