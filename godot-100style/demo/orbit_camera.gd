extends Node3D

class FollowCamera extends Camera3D:
	var arm: SpringArm3D
	var boom_length := 4.8
	var snap_requested := true
	func _physics_process(delta: float) -> void:
		# SpringArm places our parent at the safe distance first. Retraction is
		# immediate; only the return into free space is eased, always inside it.
		var safe_length := maxf(0,arm.get_hit_length())
		if snap_requested:
			boom_length = safe_length
		else:
			var eased := lerpf(boom_length,safe_length,1-exp(-8*delta))
			boom_length = minf(safe_length,move_toward(boom_length,eased,6*delta))
		position.z = boom_length-safe_length
		if snap_requested:
			reset_physics_interpolation()
			snap_requested = false

var actor: CharacterBody3D
var yaw := .35
var pitch := .16
var distance := 4.8
var camera: FollowCamera
var arm: SpringArm3D
var _dragging := false
var _target := Vector3.ZERO
func _notification(what: int) -> void:
	if what == MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT:
		_dragging = false
func _ready() -> void:
	# Actor -> follow rig -> native collision arm, all in the same physics tick.
	# Godot interpolates their final transforms together at the display rate.
	process_physics_priority = actor.process_physics_priority+10
	arm = SpringArm3D.new()
	arm.process_physics_priority = process_physics_priority+10
	arm.collision_mask = 1
	arm.margin = .12
	arm.shape = SphereShape3D.new()
	arm.shape.radius = .12
	add_child(arm)
	arm.add_excluded_object(actor.get_rid())
	var endpoint := Node3D.new()
	endpoint.position.z = distance
	arm.add_child(endpoint)
	camera = FollowCamera.new()
	camera.arm = arm
	camera.process_physics_priority = arm.process_physics_priority+10
	camera.fov = 48
	camera.near = .04
	endpoint.add_child(camera)
	camera.current = true
	snap_to_actor()
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			_dragging = event.pressed
		if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
			distance = clampf(distance-.35, 1.2, 8)
		elif event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			distance = clampf(distance+.35, 1.2, 8)
	elif event is InputEventMouseMotion and _dragging:
		yaw -= event.relative.x*.006
		pitch = clampf(pitch+event.relative.y*.004, -.45, 1.2)
func _follow_position() -> Vector3:
	# Follow step-smoothed body height, not the collider's instantaneous rise.
	# Bone/IK motion is deliberately excluded from the camera target.
	return actor.visual.global_position+Vector3.UP*.95
func _physics_process(delta: float) -> void:
	_target = _target.lerp(_follow_position(), 1-exp(-12*delta))
	global_position = _target
	rotation = Vector3(-pitch, yaw, 0)
	arm.spring_length = move_toward(arm.spring_length,distance,6*delta)
func forward() -> Vector3:
	return Vector3(-sin(yaw), 0, -cos(yaw))
func snap_to_actor() -> void:
	_target = _follow_position()
	_physics_process(0)
	arm.spring_length = distance
	camera.snap_requested = true
	reset_physics_interpolation()
