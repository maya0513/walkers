class_name Godot100StyleCharacter
extends "res://addons/godot_100style/third_party/stairs_character/stairs_character.gd"
## Captured motion -> native AnimationTree root motion -> collision movement.
## Input/camera are supplied by the host. Forward is +Z; origin is at the feet.
signal state_changed(state: StringName)
const MODEL = preload("res://addons/godot_100style/assets/gray_humanoid.glb")
const FootTargets = preload("res://addons/godot_100style/foot_targets.gd")
@export var config: Godot100StyleLocomotionConfig
var visual: Node3D
var model: Node3D
var skeleton: Skeleton3D
var animation_player: AnimationPlayer
var animation_tree: AnimationTree
var playback: AnimationNodeStateMachinePlayback
var grounding: SkeletonModifier3D
var motion_data: Dictionary
var state: StringName = &"Idle"
var dominant_clip: StringName = &"Idle"
var actual_velocity := Vector3.ZERO
var walk_speed := 0.0
var jog_speed := 0.0
var move_blend := 1.0
var contact_left := 0.0
var contact_right := 0.0
var _move_input := Vector3.ZERO
var _jogging := false
var _next_left := true
var _action_heading := 0.0
var _turn_target_heading := 0.0
var _turn_rotation_scale := 1.0
var _turn_sign := 1.0
var _turn_nominal_angle := PI*.5
var _idle_settle_remaining := 0.0
var _visual_offset := 0.0
var _step_ground_grace := 0.0
var _blocked_time := 0.0
var _blocked := false

func _ready() -> void:
	if config == null:
		config = Godot100StyleLocomotionConfig.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(config.collision_radius*2, config.standing_height, config.collision_radius*2)
	shape.margin = 0.001
	$Collider.shape = shape
	$Collider.position.y = config.standing_height*0.5
	safe_margin = 0.004
	_step_height = config.max_step_height
	floor_max_angle = deg_to_rad(config.max_slope_degrees)
	floor_snap_length = 0.28
	floor_stop_on_slope = true
	floor_constant_speed = true
	super._ready()
	visual = Node3D.new()
	visual.name = "Visual"
	add_child(visual)
	model = MODEL.instantiate()
	visual.add_child(model)
	skeleton = model.find_children("*", "Skeleton3D", true, false)[0]
	skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	animation_player = model.find_children("*", "AnimationPlayer", true, false)[0]
	animation_player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	motion_data = JSON.parse_string(FileAccess.get_file_as_string("res://addons/godot_100style/assets/motion_data.json"))
	var library: AnimationLibrary = animation_player.get_animation_library("").duplicate(true)
	animation_player.remove_animation_library("")
	animation_player.add_animation_library("", library)
	for clip: String in motion_data.clips:
		animation_player.get_animation(clip).loop_mode = Animation.LOOP_LINEAR if motion_data.clips[clip].loop else Animation.LOOP_NONE
		# Native value tracks share the exact same cyclic timing as the bones.
		var animation := animation_player.get_animation(clip)
		for side: String in ["Left", "Right"]:
			var tr := animation.add_track(Animation.TYPE_VALUE)
			animation.track_set_path(tr, NodePath(String(model.get_path_to(self))+":contact_"+side.to_lower()))
			var values: Array = motion_data.clips[clip].contacts[side]
			for i in values.size():
				animation.track_insert_key(tr, animation.length*i/(values.size()-1), 0.0 if clip == "Idle" else float(values[i]))
	walk_speed = motion_data.clips.Walk.ground_speed_m_s
	jog_speed = motion_data.clips.Jog.ground_speed_m_s
	_build_animation_tree()
	grounding = FootTargets.new()
	grounding.name = "FootTargets"
	grounding.actor = self
	skeleton.add_child(grounding)
	grounding.setup()
	animation_tree.advance(0)
	grounded = _floor_nearby()
	was_grounded = grounded

func set_move_input(direction_world: Vector3, jogging: bool = false) -> bool:
	if not direction_world.is_finite():
		return false
	_move_input = Vector3(direction_world.x, 0, direction_world.z).limit_length(1)
	_jogging = jogging
	return true

func teleport(position_world: Vector3) -> void:
	var previous := state
	global_position = position_world
	velocity = Vector3.ZERO
	actual_velocity = Vector3.ZERO
	_move_input = Vector3.ZERO
	_jogging = false
	_next_left = true
	move_blend = 1.0
	contact_left = 0.0
	contact_right = 0.0
	_visual_offset = 0
	visual.position.y = 0
	_step_ground_grace = 0
	_blocked = false
	_blocked_time = 0
	_idle_settle_remaining = 0
	grounding.reset_contacts()
	state = &"Idle"
	dominant_clip = &"Idle"
	playback.start(&"Idle", true)
	animation_tree.advance(0)
	grounded = _floor_nearby()
	was_grounded = grounded
	reset_physics_interpolation()
	if previous != state:
		state_changed.emit(state)

func animation_time() -> float:
	var phase := playback.get_current_play_position()/maxf(playback.get_current_length(), 0.001)
	return phase*float(motion_data.clips[dominant_clip].length)

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	grounded = grounded or (was_grounded and velocity.y <= 0 and _floor_nearby())
	_step_ground_grace = maxf(0, _step_ground_grace-delta)
	_idle_settle_remaining = maxf(0, _idle_settle_remaining-delta)
	var wants_move := _move_input.length_squared() > 0.001
	if _blocked and (not wants_move or not _obstacle_ahead(_move_input)):
		_blocked = false
	var heading := atan2(_move_input.x, _move_input.z) if wants_move else visual.rotation.y
	var difference := angle_difference(visual.rotation.y, heading)
	var finished := playback.get_current_play_position() >= playback.get_current_length()-.0001
	if state == &"Idle":
		if wants_move and not _blocked and _idle_settle_remaining <= 0:
			if absf(difference) > deg_to_rad(35):
				_turn(difference)
			else:
				_start()
	elif state == &"Move":
		if not wants_move or _blocked:
			_stop()
		elif absf(difference) > deg_to_rad(65):
			_stop()
	elif String(state).begins_with("Start"):
		if not wants_move:
			if playback.get_current_play_position() > playback.get_current_length()*.35:
				_stop()
			else:
				_change_state(&"Idle")
		elif absf(difference) > deg_to_rad(65):
			_stop()
		elif finished:
			_change_state(&"Move")
	elif String(state).begins_with("Stop"):
		if wants_move and not _blocked and absf(difference) <= deg_to_rad(65):
			# A new movement request interrupts braking. Finishing an entire stop
			# and start after a re-press made the controls feel unresponsive.
			if playback.get_current_play_position() < playback.get_current_length()*.5:
				_change_state(&"Move")
			else:
				_start()
		elif finished or (wants_move and not _blocked and playback.get_current_play_position() >= config.redirect_braking_seconds):
			if wants_move and not _blocked:
				if absf(difference) > deg_to_rad(65):
					_turn(difference)
				else:
					_start()
			else:
				_change_state(&"Idle")
	elif String(state).begins_with("Turn"):
		if not wants_move or absf(angle_difference(_turn_target_heading,heading))>deg_to_rad(35):
			# A changed request must not finish the old pivot first and then
			# circle back. Crossfade out and choose the latest heading next tick.
			_change_state(&"Idle")
		elif finished:
			_change_state(&"Move")
	var turning := String(state).begins_with("Turn")
	if wants_move and (state == &"Move" or String(state).begins_with("Start")):
		visual.rotation.y = rotate_toward(visual.rotation.y, heading, config.turn_speed*delta)
	var target_blend := 2.0 if _jogging else 1.0
	move_blend = move_toward(move_blend, target_blend, delta*4)
	animation_tree.set("parameters/States/Move/Cycle/blend_position", move_blend*_move_input.length() if wants_move else move_blend)
	var rate: float = config.playback_speed
	if turning:
		# Keep capture cadence. Safety caps may only slow the native timeline;
		# neither a desired completion time nor per-frame yaw catch-up speeds it up.
		var peak: float = motion_data.clips[state].peak_root_angular_speed_rad_s*_turn_rotation_scale
		rate = minf(rate,config.pivot_angular_speed/maxf(peak,.001))
		# Preserve the authored steps while retiming their quick preparation and
		# longer following swing. Bound the native clip rate over the upcoming
		# sample interval, so a fast turn does not throw a foot 20cm in one tick.
		var speeds: Array = motion_data.clips[state].foot_speed_samples_m_s
		var cursor := playback.get_current_play_position()*60.0 if playback.get_current_node()==state else 0.0
		var foot_peak := 0.0
		for i in range(maxi(0,floori(cursor)-1),mini(speeds.size(),ceili(cursor+rate*delta*60.0)+2)):
			foot_peak = maxf(foot_peak,float(speeds[i]))
		rate = minf(rate,config.turn_foot_speed/maxf(foot_peak,.001))
	if state == &"Move":
		var period: float = lerpf(float(motion_data.clips.Walk.length), float(motion_data.clips.Jog.length), clampf(move_blend-1,0,1))
		rate /= period
	animation_tree.set("parameters/Rate/scale", rate)
	dominant_clip = (&"Jog" if move_blend > 1.5 else &"Walk") if state == &"Move" else state
	animation_tree.advance(delta)
	var motion := animation_tree.get_root_motion_position()
	var world_motion := Basis(Vector3.UP, _action_heading if turning else visual.rotation.y)*motion
	if turning:
		# Preserve the captured forward opening step and following step.
		# Motion is expressed in the entry heading, while Root carries yaw.
		# Use the native blended root pose. Summing crossfaded deltas discarded
		# part of the captured angle, then rotated a standing body to catch up.
		# The accumulator reaches the clip's exact final yaw with its footstep.
		var root_rotation := animation_tree.get_root_motion_rotation_accumulator()
		var yaw := fposmod(2*atan2(root_rotation.y,root_rotation.w)*_turn_sign,TAU)
		if yaw > TAU-.001:
			yaw = 0
		visual.rotation.y = _action_heading+_turn_sign*minf(yaw,_turn_nominal_angle)*_turn_rotation_scale
		# Warped angles must warp the travel frame as well. Otherwise a 113°
		# request follows a 180° path while the body/feet only turn 113°.
		world_motion = Basis(Vector3.UP,_action_heading+_turn_sign*yaw*(_turn_rotation_scale-1.0))*motion
	if _blocked or state == &"Idle":
		world_motion = Vector3.ZERO
	velocity.x = world_motion.x/delta
	velocity.z = world_motion.z/delta
	desired_velocity = Vector3(velocity.x, 0, velocity.z)
	velocity.y -= config.gravity*delta
	var old := global_position
	move_and_stair_step()
	var rise := global_position.y-old.y
	grounded = is_on_floor() or (velocity.y <= 0 and _step_ground_grace > 0) or (was_grounded and velocity.y <= 0 and _floor_nearby())
	if absf(rise) > 0.035 and grounded:
		_visual_offset -= rise
	actual_velocity = (global_position-old)/delta
	if state == &"Move" and grounded and Vector2(actual_velocity.x, actual_velocity.z).length() < 0.035 and world_motion.length() > .002:
		_blocked_time += delta
		if _blocked_time > .15 and _obstacle_ahead(_move_input):
			_blocked = true
	else:
		_blocked_time = 0
	_visual_offset = move_toward(_visual_offset, 0, delta*1.8)
	visual.position.y = _visual_offset
	skeleton.advance(delta)

func _turn(difference: float) -> void:
	_action_heading = visual.rotation.y
	_turn_target_heading = visual.rotation.y+difference
	_turn_sign = signf(difference)
	_turn_nominal_angle = PI if absf(difference)>deg_to_rad(112.5) else PI*.5
	_turn_rotation_scale = absf(difference)/_turn_nominal_angle
	_change_state(StringName(("Turn180" if _turn_nominal_angle == PI else "Turn90")+("L" if difference > 0 else "R")))

func _start() -> void:
	_change_state(StringName(("StartJog" if _jogging else "StartWalk")+("L" if _next_left else "R")))
	_next_left = not _next_left

func _stop() -> void:
	var phase := fposmod(playback.get_current_play_position()/maxf(playback.get_current_length(),.001),1)
	var left := phase < .25 or phase > .75
	var jogging := move_blend > 1.5
	if String(state).begins_with("Start"):
		left = String(state).ends_with("L")
		jogging = "Jog" in String(state)
	_change_state(StringName(("StopJog" if jogging else "StopWalk")+("L" if left else "R")))

func _change_state(next: StringName) -> void:
	if state == next:
		return
	if next == &"Idle":
		# Let the native crossfade clear the old root rotation before choosing a
		# new pivot. Otherwise an interrupted L turn contaminates the next R turn.
		_idle_settle_remaining = .20/maxf(config.playback_speed,.01)
		grounding.reset_contacts()
	if next == &"Move":
		# A mirrored right start ends at the opposite half-cycle. Native seek
		# aligns the blended gait and its contact tracks without a pose jump.
		var action := String(state).begins_with("Start") or String(state).begins_with("Stop")
		var phase := 0.5 if action and String(state).ends_with("R") else 0.0
		if String(state).begins_with("Turn"):
			phase = float(motion_data.clips[state].exit_walk_phase)
			move_blend = 1.0
		animation_tree.set("parameters/States/Move/Seek/seek_request",phase)
		# Enter at the start clip's gait, then blend toward the current Shift
		# request. Releasing Shift during a jog start must not snap to Walk.
		if action:
			move_blend = 2.0 if "Jog" in String(state) else 1.0
	state = next
	playback.travel(next)
	state_changed.emit(next)

func _floor_nearby() -> bool:
	var q := PhysicsRayQueryParameters3D.create(global_position+Vector3.UP*.035, global_position-Vector3.UP*.05, config.ground_mask, [get_rid()])
	return not get_world_3d().direct_space_state.intersect_ray(q).is_empty()

func _obstacle_ahead(direction: Vector3) -> bool:
	if direction.length_squared() < .01:
		return false
	var q := PhysicsShapeQueryParameters3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(.15, .1, .15)
	q.shape = shape
	q.transform.origin = global_position+direction.normalized()*.34+Vector3.UP*(config.max_step_height+.08)
	q.collision_mask = config.ground_mask
	q.exclude = [get_rid()]
	return not get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

func stair_step_up() -> void:
	# Jolt compatibility: the upstream algorithm remains unchanged.
	var old_y := global_position.y
	var saved := velocity
	var probe := Vector3(velocity.x, 0, velocity.z)
	if probe.length() > .01:
		probe = probe.normalized()*maxf(probe.length(), .045/get_physics_process_delta_time())
		velocity.x = probe.x
		velocity.z = probe.z
	global_position.y += .006
	super.stair_step_up()
	velocity = saved
	var rise := global_position.y-old_y
	if rise < .01 or rise > config.max_step_height+.001:
		global_position.y = old_y
	elif rise > .04:
		_step_ground_grace = .09

func _clip(name: StringName, normalized: bool = false) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = name
	if normalized:
		node.use_custom_timeline = true
		node.timeline_length = 1.0
		node.stretch_time_scale = true
		node.loop_mode = Animation.LOOP_LINEAR
	return node

func _build_animation_tree() -> void:
	var states := AnimationNodeStateMachine.new()
	var space := AnimationNodeBlendSpace1D.new()
	space.min_space = 0
	space.max_space = 2
	# Fixed normalized timeline prevents a terrain stride blend from seeking
	# the gait phase backwards when the mix changes. Native TimeScale retains
	# the source walk/jog periods.
	space.sync_mode = AnimationNodeBlendSpace1D.SYNC_MODE_CYCLIC_CONSTANT
	space.cyclic_length = 1.0
	for i in 3:
		space.add_blend_point(_clip([&"Idle", &"Walk", &"Jog"][i],true), float(i), -1, [&"Idle", &"Walk", &"Jog"][i])
	var move_tree := AnimationNodeBlendTree.new()
	move_tree.add_node(&"Cycle",space)
	move_tree.add_node(&"Seek",AnimationNodeTimeSeek.new())
	move_tree.connect_node(&"Seek",0,&"Cycle")
	move_tree.connect_node(&"output",0,&"Seek")
	states.add_node(&"Move",move_tree)
	for name: String in motion_data.clips:
		if name not in ["Walk", "Jog"]:
			states.add_node(StringName(name), _clip(StringName(name)))
	for from: StringName in states.get_node_list():
		for to: StringName in states.get_node_list():
			if from == to or from == &"End" or to == &"Start":
				continue
			var transition := AnimationNodeStateMachineTransition.new()
			transition.xfade_time = .20 if to == &"Idle" else .10
			states.add_transition(from, to, transition)
	var blend := AnimationNodeBlendTree.new()
	blend.add_node(&"States", states)
	blend.add_node(&"Rate", AnimationNodeTimeScale.new())
	blend.connect_node(&"Rate", 0, &"States")
	blend.connect_node(&"output", 0, &"Rate")
	animation_tree = AnimationTree.new()
	model.add_child(animation_tree)
	animation_tree.tree_root = blend
	animation_tree.anim_player = animation_tree.get_path_to(animation_player)
	animation_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for i in animation_player.get_animation("Walk").get_track_count():
		var path := animation_player.get_animation("Walk").track_get_path(i)
		if path.get_concatenated_subnames() == "Root":
			animation_tree.root_motion_track = path
			break
	animation_tree.active = true
	playback = animation_tree.get("parameters/States/playback")
	playback.start(&"Idle", true)
