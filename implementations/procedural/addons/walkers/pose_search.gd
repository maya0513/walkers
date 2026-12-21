class_name LocomotionPoseSearch
extends RefCounted
## Pose-search component for the character's own animation library. Features
## use foot/hand positions, foot velocities, pelvis height and real contacts.
## Runtime transitions filter the library by intent, then choose an entry pose.

const FEATURE_BONES := ["LeftFoot", "RightFoot", "LeftHand", "RightHand", "Hips"]
var metadata: Dictionary
var skeleton: Skeleton3D
var height: float = 1.78
var animations: Dictionary = {}
var bindings: Dictionary = {}
var database: Dictionary = {}
var query: Dictionary = {}
var search_count := 0
var last_result: Dictionary = {}
var _rest: Array[Transform3D] = []
var _parents: Array[int] = []
var _order: Array[int] = []
var _features: Array[int] = []
var _previous: Array[Vector3] = []
var _indexed_motion_scale: float = -1.0
var _animation_root: Node
var _invalidation_callbacks: Dictionary = {}

func setup(player: AnimationPlayer, target: Skeleton3D, library_metadata: Dictionary, character_height: float) -> void:
	for clip: String in _invalidation_callbacks:
		(animations[clip] as Animation).changed.disconnect(_invalidation_callbacks[clip])
	animations.clear()
	bindings.clear()
	database.clear()
	_invalidation_callbacks.clear()
	_rest.clear()
	_parents.clear()
	_order.clear()
	_features.clear()
	reset_capture()
	skeleton = target
	metadata = library_metadata
	height = maxf(character_height, .1)
	var required: Dictionary = {}
	for name in FEATURE_BONES:
		var index := skeleton.find_bone(name)
		assert(index >= 0, "Pose search requires Humanoid bone " + name)
		_features.append(index)
		while index >= 0:
			required[index] = true
			index = skeleton.get_bone_parent(index)
	for i in range(skeleton.get_bone_count()):
		_rest.append(skeleton.get_bone_rest(i))
		_parents.append(skeleton.get_bone_parent(i))
		if required.has(i):
			_order.append(i)
	_order.sort_custom(func(a: int, b: int) -> bool: return _depth(a) < _depth(b))
	_animation_root = player.get_node(player.root_node)
	for name: String in metadata.clips:
		var animation := player.get_animation(name)
		animations[name] = animation
		_animation_changed(name)
		var callback := _animation_changed.bind(name)
		_invalidation_callbacks[name] = callback
		animation.changed.connect(callback)

func _animation_changed(clip: String) -> void:
	var animation: Animation = animations[clip]
	var tracks: Dictionary = {}
	for i in range(animation.get_track_count()):
		if not animation.track_is_enabled(i):
			continue
		var path := animation.track_get_path(i)
		if path.get_subname_count() != 1 or _animation_root.get_node_or_null(NodePath(path.get_concatenated_names())) != skeleton:
			continue
		var bone := skeleton.find_bone(String(path.get_subname(0)))
		if bone not in _order:
			continue
		var indices: Vector3i = tracks.get(bone,Vector3i(-1,-1,-1))
		match animation.track_get_type(i):
			Animation.TYPE_POSITION_3D: indices.x = i
			Animation.TYPE_ROTATION_3D: indices.y = i
			Animation.TYPE_SCALE_3D: indices.z = i
		tracks[bone] = indices
	bindings[clip] = tracks
	database.erase(clip)

func _depth(index: int) -> int:
	var result := 0
	while index >= 0:
		result += 1
		index = _parents[index]
	return result

func sample_globals(clip: String, seconds: float) -> Dictionary:
	var info: Dictionary = metadata.clips[clip]
	var time := fposmod(seconds, float(info.duration)) if info.loop else clampf(seconds, 0, float(info.duration))
	var animation: Animation = animations[clip]
	var tracks: Dictionary = bindings[clip]
	var globals: Dictionary = {}
	for bone in _order:
		var pose := _rest[bone]
		var indices: Vector3i = tracks.get(bone, Vector3i(-1,-1,-1))
		if indices.x >= 0:
			# Humanoid translation keys are normalised on import. Match the
			# AnimationMixer's Skeleton3D post-processing before evaluating FK.
			pose.origin = animation.position_track_interpolate(indices.x, time) * skeleton.motion_scale
		var rotation := pose.basis.get_rotation_quaternion()
		var scale := pose.basis.get_scale()
		if indices.y >= 0:
			rotation = animation.rotation_track_interpolate(indices.y, time)
		if indices.z >= 0:
			scale = animation.scale_track_interpolate(indices.z, time)
		var basis := Basis(rotation)
		pose.basis = Basis(basis.x*scale.x,basis.y*scale.y,basis.z*scale.z)
		globals[bone] = pose if _parents[bone] < 0 else (globals[_parents[bone]] as Transform3D) * pose
	return globals

func sample_feet(clip: String, seconds: float) -> Array[Transform3D]:
	var globals := sample_globals(clip,seconds)
	return [globals[_features[0]],globals[_features[1]]]

func sample_positions(clip: String, seconds: float) -> Array[Vector3]:
	var globals := sample_globals(clip,seconds)
	var positions: Array[Vector3] = []
	for bone in _features:
		positions.append((globals[bone] as Transform3D).origin)
	return positions

func _vector(positions: Array[Vector3], before: Array[Vector3], after: Array[Vector3], elapsed: float) -> PackedFloat32Array:
	var values := PackedFloat32Array()
	for i in range(4):
		var p := (positions[i]-positions[4]) / height
		values.append_array(PackedFloat32Array([p.x,p.y,p.z]))
	values.append(positions[4].y / height)
	for i in range(2):
		var v := ((after[i]-after[4])-(before[i]-before[4])) / maxf(elapsed * height, .000001)
		values.append_array(PackedFloat32Array([v.x,v.y,v.z]))
	values.append((after[4].y-before[4].y)/maxf(elapsed*height,.000001))
	return values

func reset_capture() -> void:
	_previous.clear()
	query.clear()

func capture(delta: float, contacts: Array[bool], final_pose: Array[Transform3D] = []) -> void:
	var positions: Array[Vector3] = []
	for bone in _features:
		positions.append(final_pose[bone].origin if final_pose.size() == _rest.size() else skeleton.get_bone_global_pose(bone).origin)
	query = {"features":_vector(positions, positions if _previous.is_empty() else _previous, positions, delta), "contacts":contacts.duplicate()}
	_previous = positions

func _contacts(clip: String, seconds: float) -> Array[bool]:
	var info: Dictionary = metadata.clips[clip]
	var samples: Array = info.get("contact_states", [])
	var explicit := not samples.is_empty()
	if not explicit:
		samples = info.contacts
	var index := clampi(roundi(seconds / float(info.duration) * (samples.size()-1)), 0, samples.size()-1)
	return [bool(samples[index][0]),bool(samples[index][1])] if explicit else [float(samples[index][0])>.72,float(samples[index][1])>.72]

func _index_clip(clip: String) -> void:
	if not is_equal_approx(_indexed_motion_scale, skeleton.motion_scale):
		database.clear()
		_indexed_motion_scale = skeleton.motion_scale
	if database.has(clip):
		return
	var info: Dictionary = metadata.clips[clip]
	var rows: Array[Dictionary] = []
	var dt := 1.0 / float(metadata.get("fps",60))
	for frame in range(int(info.frames)+(0 if info.loop else 1)):
		var time := float(info.duration)*frame/int(info.frames)
		var first := time-dt if info.loop else maxf(0,time-dt)
		var last := time+dt if info.loop else minf(float(info.duration),time+dt)
		rows.append({"clip":clip,"time":time,"features":_vector(sample_positions(clip,time),sample_positions(clip,first),sample_positions(clip,last),last-first),"contacts":_contacts(clip,time)})
	database[clip] = rows

func search(clips: Array[String], preferred: String, entry_fraction: float = 1.0) -> Dictionary:
	var result := {"clip":preferred,"time":0.0,"cost":INF}
	if query.is_empty():
		return result
	var current: PackedFloat32Array = query.features
	for clip in clips:
		_index_clip(clip)
		for row: Dictionary in database[clip]:
			if float(row.time) > float(metadata.clips[clip].duration)*clampf(entry_fraction,0,1)+.000001:
				continue
			var candidate: PackedFloat32Array = row.features
			var cost := 0.0 if clip == preferred else .00000001
			for i in range(current.size()):
				var weight := 1.0 if i < 6 or i == 12 else .25 if i < 12 else .04
				cost += weight * pow(current[i]-candidate[i],2)
			if query.contacts.size() == 2:
				for side in range(2):
					if bool(query.contacts[side]) != bool(row.contacts[side]):
						cost += .04
			if cost < float(result.cost):
				result = {"clip":clip,"time":float(row.time),"cost":cost}
	search_count += 1
	last_result = result
	return result
