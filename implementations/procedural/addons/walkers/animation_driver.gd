class_name LocomotionAnimator
extends Node
## Manual physics evaluation. Both gaits have a one-second normalized timeline.

signal state_changed(previous: StringName, current: StringName)

var tree: AnimationTree
var player: AnimationPlayer
var playback: AnimationNodeStateMachinePlayback
var config: LocomotionConfig
var metadata: Dictionary
var state: StringName = &"Idle"
var state_time: float = 0.0
var phase: float = 0.0
var blend: float = 0.0
var contacts: Vector2 = Vector2.ONE
# Optional schema 3 geometry contact and modeled vertical support load. These
# deliberately do not stand in for the continuous IK correction weight above.
var contact_states: Array[bool] = []
var loads: Vector2 = Vector2.ZERO
var support_regions: Array[String] = ["sole", "sole"]
# Schema 3 offsets are in rest-skeleton space, relative to each ankle.
var support_offsets: Array[Vector3] = []
# Optional schema 3 skin bindings for each continuous support point. Weighted
# rest positions use metadata.support_material_space, not ankle-offset space.
var support_materials: Array = []
var next_left: bool = true
var forced_turn: bool = false
var gaits: Array[Dictionary] = []
var stride_scale: float = 1.0
var effective_stride_scale: float = 1.0
var stride_warp := LocomotionStrideWarp.new()
var pose_search: LocomotionPoseSearch
var pose_library: LocomotionPoseSearch
var foot_targets: Array[Transform3D] = []
var foot_clearance := Vector2.ZERO
var foot_inertia := LocomotionFootInertializer.new()
var _actual_speed: float = 0.0
var _intent_speed: float = 0.0
var _transition_stride_scale: float = 1.0
var pose_query_globals: Array[Transform3D] = []

func initialize(animation_player: AnimationPlayer, animation_tree: AnimationTree, settings: LocomotionConfig) -> void:
	player = animation_player
	tree = animation_tree
	config = settings
	gaits = config.gait_points()
	metadata = JSON.parse_string(FileAccess.get_file_as_string(config.motion_metadata))
	for gait_point: Dictionary in gaits:
		assert(metadata.clips.has(String(gait_point.animation)), "Missing gait metadata: " + String(gait_point.animation))
		if float(gait_point.stride) <= 0.0:
			var info: Dictionary = metadata.clips[String(gait_point.animation)]
			gait_point.stride = float(info.get("nominal_speed", gait_point.speed)) * float(info.duration)
		assert(float(gait_point.stride) > 0.0, "Stride length must be positive")
	var library := AnimationLibrary.new()
	for clip: String in metadata.clips:
		for imported: StringName in player.get_animation_list():
			if String(imported) == clip or String(imported).ends_with("/" + clip):
				var animation: Animation = player.get_animation(imported).duplicate(true)
				animation.loop_mode = Animation.LOOP_LINEAR if metadata.clips[clip].loop else Animation.LOOP_NONE
				library.add_animation(clip, animation)
				break
		assert(library.has_animation(clip), "Missing locomotion animation: " + clip)
	for old: StringName in player.get_animation_library_list():
		player.remove_animation_library(old)
	player.add_animation_library(&"", library)
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	tree.anim_player = tree.get_path_to(player)
	tree.root_node = tree.get_path_to(player.get_node(player.root_node))
	tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	tree.deterministic = true
	var machine := AnimationNodeStateMachine.new()
	for clip: String in metadata.clips:
		if clip in ["Walk", "Jog"]:
			continue
		var node := AnimationNodeAnimation.new()
		node.animation = clip
		var entry := AnimationNodeBlendTree.new()
		entry.add_node(&"Clip", node)
		entry.add_node(&"Entry", AnimationNodeTimeSeek.new())
		entry.connect_node(&"Entry", 0, &"Clip")
		entry.connect_node(&"output", 0, &"Entry")
		machine.add_node(clip, entry)
	var space := AnimationNodeBlendSpace1D.new()
	space.min_space = 0.0
	space.max_space = float(gaits[-1].speed)
	space.sync_mode = AnimationNodeBlendSpace1D.SYNC_MODE_CYCLIC_CONSTANT
	space.cyclic_length = 1.0
	for point: Dictionary in gaits:
		var clip_node := AnimationNodeAnimation.new()
		clip_node.animation = point.animation
		clip_node.use_custom_timeline = true
		clip_node.timeline_length = 1.0
		clip_node.stretch_time_scale = true
		clip_node.loop_mode = Animation.LOOP_LINEAR
		space.add_blend_point(clip_node, point.speed, -1, point.animation)
	var move := AnimationNodeBlendTree.new()
	move.add_node(&"Gait", space)
	move.add_node(&"Phase", AnimationNodeTimeSeek.new())
	move.connect_node(&"Phase", 0, &"Gait")
	move.connect_node(&"output", 0, &"Phase")
	machine.add_node(&"Move", move)
	var states := machine.get_node_list()
	for a: StringName in states:
		for b: StringName in states:
			if a == b or a in [&"Start", &"End"] or b in [&"Start", &"End"]:
				continue
			var transition := AnimationNodeStateMachineTransition.new()
			transition.xfade_time = 0.14
			transition.reset = true
			machine.add_transition(a, b, transition)
	tree.tree_root = machine
	tree.active = true
	playback = tree.get("parameters/playback")
	playback.start(&"Idle")
	tree.advance(0)
	if config.pose_search_enabled or config.inertial_foot_targets:
		pose_library = LocomotionPoseSearch.new()
		pose_library.setup(player, _find_skeleton(player.get_node(player.root_node)), metadata, config.character_height)
		if config.pose_search_enabled:
			pose_search = pose_library

func _find_skeleton(node: Node) -> Skeleton3D:
	if node is Skeleton3D:
		return node
	for child in node.get_children():
		var result := _find_skeleton(child)
		if result != null:
			return result
	return null

func change(next_state: StringName, enter_phase: float = 0.0) -> void:
	if state == next_state:
		return
	var entry_time := 0.0
	if pose_search != null and (String(next_state).begins_with("Start") or String(next_state).begins_with("Stop")):
		var prefix := String(next_state).left(-1)
		var candidates: Array[String] = [prefix+"L", prefix+"R"]
		var fraction := config.pose_search_entry_fraction
		if prefix.begins_with("Stop"):
			var duration := float(metadata.clips[String(next_state)].duration)
			var remaining := _actual_speed / maxf(config.braking,.01) + .05
			fraction = minf(fraction, maxf(0,(duration-remaining)/duration))
		var match_pose := pose_search.search(candidates, String(next_state), fraction)
		next_state = StringName(match_pose.clip)
		entry_time = float(match_pose.time)
	var previous := state
	state = next_state
	state_time = entry_time
	_transition_stride_scale = _transition_scale(String(state),entry_time)
	foot_inertia.transition()
	playback.travel(state)
	if state == &"Move":
		phase = enter_phase
		tree.set("parameters/Move/Phase/seek_request", phase)
	state_changed.emit(previous, state)

func reset_to_idle() -> void:
	# A teleport/reset must not crossfade from the previous moving pose or use
	# its contact metadata while the new visual pose has already become Idle.
	change(&"Idle")
	forced_turn = false
	state_time = 0.0
	phase = 0.0
	blend = 0.0
	next_left = true
	stride_scale = 1.0
	effective_stride_scale = 1.0
	stride_warp.reset()
	foot_inertia.reset()
	foot_targets = []
	_actual_speed = 0.0
	_intent_speed = 0.0
	_transition_stride_scale = 1.0
	foot_clearance = Vector2.ZERO
	pose_query_globals = []
	if pose_search != null:
		pose_search.reset_capture()
	playback.start(&"Idle")
	tree.set("parameters/Idle/Entry/seek_request", 0.0)
	tree.advance(0.0)
	contacts = _sample_contacts("Idle", 0.0)
	support_regions = _sample_regions("Idle", 0.0)
	support_offsets = _sample_support_offsets("Idle", 0.0)
	support_materials = _sample_support_materials("Idle", 0.0)
	contact_states = _sample_contact_states("Idle", 0.0)
	loads = _sample_loads("Idle", 0.0)

func begin_turn(angle: float) -> void:
	forced_turn = true
	var magnitude := "180" if absf(angle) > deg_to_rad(135) else "90"
	change(StringName("Turn" + magnitude + ("L" if angle > 0 else "R")))

func turn_duration() -> float:
	return float(metadata.clips[String(state)].duration) if String(state).begins_with("Turn") else 0.0

func tick(delta: float, speed: float, intent_speed: float) -> void:
	_actual_speed = speed
	_intent_speed = intent_speed
	if pose_search != null:
		pose_search.capture(delta, contact_states, pose_query_globals)
	var moving := intent_speed > 0.04
	var gait_mix := _gait_mix(intent_speed)
	var gait: String = String(gait_mix.b.transition if gait_mix.weight > .5 else gait_mix.a.transition)
	var stop_mix := _gait_mix(speed)
	var stop_prefix: String = String(stop_mix.b.transition if stop_mix.weight > .5 else stop_mix.a.transition)
	var side := "L" if next_left else "R"
	if String(state).begins_with("Turn"):
		forced_turn = false
		if moving:
			change(StringName("Start" + gait + side))
		elif state_time >= turn_duration():
			change(&"Idle")
	elif state == &"Idle":
		if moving:
			change(StringName("Start" + gait + side))
			next_left = not next_left
	elif String(state).begins_with("Start"):
		if not moving:
			change(StringName("Stop" + stop_prefix + side))
		elif state_time >= float(metadata.clips[String(state)].duration) - 0.02:
			change(&"Move", float(metadata.clips[String(state)].exit_phase))
	elif state == &"Move":
		if not moving:
			change(StringName("Stop" + stop_prefix + ("L" if contacts.x > contacts.y else "R")))
	elif String(state).begins_with("Stop"):
		if moving:
			change(StringName("Start" + gait + side))
		elif state_time >= float(metadata.clips[String(state)].duration) - 0.02 and speed <= .08:
			change(&"Idle")
	var rate := 1.0
	if state == &"Move":
		blend = clampf((speed - config.walk_speed) / (config.jog_speed - config.walk_speed), 0.0, 1.0)
		tree.set("parameters/Move/Gait/blend_position", speed)
		var mix := _gait_mix(speed)
		var stride := lerpf(float(mix.a.stride), float(mix.b.stride), float(mix.weight))
		var reference_speed := lerpf(float(mix.a.speed), float(mix.b.speed), float(mix.weight))
		stride_warp.update(delta, speed, stride, reference_speed, stride_scale, config)
		effective_stride_scale = stride_warp.spatial_scale
		rate = stride_warp.phase_rate
		phase = fposmod(phase + delta * rate, 1.0)
		# The distance phase is the single clock, including during crossfades.
		tree.set("parameters/Move/Phase/seek_request", phase)
	state_time += delta * rate
	if state != &"Move":
		tree.set("parameters/"+String(state)+"/Entry/seek_request", state_time)
	tree.advance(delta * rate)
	if state == &"Move":
		var mix := _gait_mix(speed)
		contacts = _sample_contacts(String(mix.a.animation), phase).lerp(_sample_contacts(String(mix.b.animation), phase), float(mix.weight))
	else:
		contacts = _sample_contacts(String(state), state_time / maxf(float(metadata.clips[String(state)].duration), 0.001))
		if String(state).begins_with("Start") or String(state).begins_with("Stop"):
			stride_warp.track_scale(delta,_transition_stride_scale*stride_scale,config)
		else:
			stride_warp.relax(delta, stride_scale, config)
		effective_stride_scale = stride_warp.spatial_scale

	_update_support_regions(speed)
	_update_support_offsets(speed)
	_update_support_materials(speed)
	_update_contact_state(speed)
	_update_foot_targets(delta,rate,speed)

func _transition_scale(clip: String, entry: float) -> float:
	if not config.stride_warp_enabled or not (clip.begins_with("Start") or clip.begins_with("Stop")):
		return 1.0
	var start := clip.begins_with("Start")
	var gait := clip.substr(5 if start else 4).left(-1)
	if not metadata.clips.has(gait):
		return 1.0
	var duration := float(metadata.clips[clip].duration)
	var remaining := maxf(duration-entry,.001)
	var u := clampf(entry/duration,0,1)
	# Integral of the authored quintic start/stop amplitude. This is a
	# reference travel envelope, not a measured root-motion trajectory.
	var integral := 2.5*pow(u,4)-3.0*pow(u,5)+pow(u,6)
	var source_distance := float(metadata.clips[gait].nominal_speed)*duration*(.5-integral if start else .5-u+integral)
	var goal := _intent_speed if start else 0.0
	var acceleration := maxf(config.acceleration if goal > _actual_speed else config.braking,.01)
	var reaching := minf(absf(goal-_actual_speed)/acceleration,remaining)
	var end_speed := move_toward(_actual_speed,goal,acceleration*remaining)
	var distance := (_actual_speed+end_speed)*.5*reaching+end_speed*(remaining-reaching)
	return clampf(distance/maxf(source_distance,.001),config.transition_stride_min,config.stride_max_scale)

func _clip_foot_frame(clip: String, time: float) -> Dictionary:
	var info: Dictionary = metadata.clips[clip]
	var feet := pose_library.sample_feet(clip,time)
	var normalized := fposmod(time/float(info.duration),1.0) if info.loop else clampf(time/float(info.duration),0,1)
	var offsets := _sample_support_offsets(clip,normalized)
	var clearance := Vector2.ZERO
	if offsets.size() == 2:
		for side in range(2):
			var bone := pose_library.skeleton.find_bone("LeftFoot" if side == 0 else "RightFoot")
			var point := pose_library.skeleton.get_bone_global_rest(bone).basis.inverse()*offsets[side]
			clearance[side] = maxf(0,(feet[side]*point).y)
	return {"feet":feet,"clearance":clearance}

func _source_foot_frame(speed: float, previous_seconds: float = 0.0) -> Dictionary:
	if state != &"Move":
		return _clip_foot_frame(String(state),state_time-previous_seconds)
	var mix := _gait_mix(speed)
	var source_phase := phase-previous_seconds
	var a := _clip_foot_frame(String(mix.a.animation),source_phase*float(metadata.clips[String(mix.a.animation)].duration))
	var b := _clip_foot_frame(String(mix.b.animation),source_phase*float(metadata.clips[String(mix.b.animation)].duration))
	return {"feet":[a.feet[0].interpolate_with(b.feet[0],float(mix.weight)),a.feet[1].interpolate_with(b.feet[1],float(mix.weight))],
		"clearance":(a.clearance as Vector2).lerp(b.clearance,float(mix.weight))}

func _update_foot_targets(delta: float, rate: float, speed: float) -> void:
	if not config.inertial_foot_targets or pose_library == null:
		foot_targets = []
		foot_clearance = Vector2.ZERO
		return
	var current := _source_foot_frame(speed)
	var previous := _source_foot_frame(speed,delta*rate)
	var current_feet: Array[Transform3D] = []
	var previous_feet: Array[Transform3D] = []
	current_feet.assign(current.feet)
	previous_feet.assign(previous.feet)
	foot_targets = foot_inertia.evaluate(current_feet,previous_feet,delta,config.foot_inertia_duration,current.clearance,previous.clearance)
	foot_clearance = foot_inertia.clearance

func _update_contact_state(speed: float) -> void:
	if state == &"Move":
		var mix := _gait_mix(speed)
		var a := _sample_contact_states(String(mix.a.animation), phase)
		var b := _sample_contact_states(String(mix.b.animation), phase)
		contact_states = []
		if a.size() == 2 and b.size() == 2:
			for side in range(2):
				contact_states.append(lerpf(float(a[side]), float(b[side]), float(mix.weight)) >= .5)
		loads = _sample_loads(String(mix.a.animation), phase).lerp(_sample_loads(String(mix.b.animation), phase), float(mix.weight))
	else:
		var normalized := state_time / maxf(float(metadata.clips[String(state)].duration), .001)
		contact_states = _sample_contact_states(String(state), normalized)
		loads = _sample_loads(String(state), normalized)

func _sample_contact_states(clip: String, normalized: float) -> Array[bool]:
	var samples: Array = metadata.clips[clip].get("contact_states", [])
	if samples.is_empty():
		return []
	var sample: Array = samples[clampi(roundi(clampf(normalized, 0.0, 1.0) * (samples.size() - 1)), 0, samples.size() - 1)]
	return [bool(sample[0]), bool(sample[1])]

func _sample_loads(clip: String, normalized: float) -> Vector2:
	var samples: Array = metadata.clips[clip].get("loads", [])
	if samples.is_empty():
		return Vector2.ZERO
	var index := clampf(normalized, 0.0, 1.0) * (samples.size() - 1)
	var a := mini(int(index), samples.size() - 1)
	var b := mini(a + 1, samples.size() - 1)
	return Vector2(samples[a][0], samples[a][1]).lerp(Vector2(samples[b][0], samples[b][1]), index - a)

func is_contacting(side: int) -> bool:
	# Legacy clips retain hysteresis in grounding, rather than manufacturing a
	# new landing time from IK weights for the explicit-contact format.
	return contact_states[side] if contact_states.size() == 2 else contacts[side] > .72

func _update_support_materials(speed: float) -> void:
	if state == &"Move":
		var mix := _gait_mix(speed)
		var a := _sample_support_materials(String(mix.a.animation), phase)
		var b := _sample_support_materials(String(mix.b.animation), phase)
		support_materials = _blend_support_materials(a, b, float(mix.weight))
	else:
		support_materials = _sample_support_materials(String(state), state_time / maxf(float(metadata.clips[String(state)].duration), .001))

func _sample_support_materials(clip: String, normalized: float) -> Array:
	var samples: Array = metadata.clips[clip].get("support_materials", [])
	if samples.is_empty():
		return []
	var index := clampf(normalized, 0, 1) * (samples.size() - 1)
	var a := mini(int(index), samples.size() - 1)
	var b := mini(a + 1, samples.size() - 1)
	return _blend_support_materials(samples[a], samples[b], index - a)

func _blend_support_materials(a: Array, b: Array, weight: float) -> Array:
	if a.size() != 2 or b.size() != 2:
		return []
	var result: Array = []
	for side in range(2):
		var merged: Dictionary = {}
		for source in range(2):
			var scale := 1.0 - weight if source == 0 else weight
			var entries: Array = a[side] if source == 0 else b[side]
			for entry: Dictionary in entries:
				var name := String(entry.bone)
				if not merged.has(name):
					merged[name] = {"bone":name, "position":Vector3.ZERO, "weight":0.0}
				var position_value = entry.position
				var position: Vector3 = position_value if position_value is Vector3 else Vector3(position_value[0], position_value[1], position_value[2])
				merged[name].position += position * scale
				merged[name].weight += float(entry.weight) * scale
		result.append(merged.values())
	return result

func _update_support_regions(speed: float) -> void:
	if state == &"Move":
		var mix := _gait_mix(speed)
		var point: Dictionary = mix.b if float(mix.weight) > .5 else mix.a
		support_regions = _sample_regions(String(point.animation), phase)
	else:
		support_regions = _sample_regions(String(state), state_time / maxf(float(metadata.clips[String(state)].duration), .001))

func _sample_contacts(clip: String, normalized: float) -> Vector2:
	var samples: Array = metadata.clips[clip].contacts
	var index := clampf(normalized, 0.0, 1.0) * (samples.size() - 1)
	var a := mini(int(index), samples.size() - 1)
	var b := mini(a + 1, samples.size() - 1)
	return Vector2(samples[a][0], samples[a][1]).lerp(Vector2(samples[b][0], samples[b][1]), index - a)

func _gait_mix(speed: float) -> Dictionary:
	for i in range(1, gaits.size()):
		if speed <= float(gaits[i].speed):
			var weight := clampf((speed-float(gaits[i-1].speed))/maxf(float(gaits[i].speed)-float(gaits[i-1].speed),.01),0,1)
			return {"a":gaits[i-1],"b":gaits[i],"weight":weight}
	return {"a":gaits[-1],"b":gaits[-1],"weight":0.0}

func _sample_regions(clip: String, normalized: float) -> Array[String]:
	var info: Dictionary = metadata.clips[clip]
	if not info.has("support_regions"):
		return ["sole", "sole"]
	var samples: Array = info.support_regions
	var sample: Array = samples[clampi(int(clampf(normalized, 0, 1) * (samples.size()-1)), 0, samples.size()-1)]
	return [String(sample[0]), String(sample[1])]

func _update_support_offsets(speed: float) -> void:
	if state == &"Move":
		var mix := _gait_mix(speed)
		var a := _sample_support_offsets(String(mix.a.animation), phase)
		var b := _sample_support_offsets(String(mix.b.animation), phase)
		if a.size() == 2 and b.size() == 2:
			support_offsets = [a[0].lerp(b[0], float(mix.weight)), a[1].lerp(b[1], float(mix.weight))]
		else:
			support_offsets = []
	else:
		support_offsets = _sample_support_offsets(String(state), state_time / maxf(float(metadata.clips[String(state)].duration), .001))

func _sample_support_offsets(clip: String, normalized: float) -> Array[Vector3]:
	var samples: Array = metadata.clips[clip].get("support_offsets", [])
	if samples.is_empty():
		return []
	var index := clampf(normalized, 0, 1) * (samples.size() - 1)
	var a := mini(int(index), samples.size() - 1)
	var b := mini(a + 1, samples.size() - 1)
	var values: Array[Vector3] = []
	for side in range(2):
		var left: Array = samples[a][side]
		var right: Array = samples[b][side]
		values.append(Vector3(left[0],left[1],left[2]).lerp(Vector3(right[0],right[1],right[2]), index - a))
	return values
