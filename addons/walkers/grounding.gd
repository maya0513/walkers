class_name HumanoidGrounding
extends SkeletonModifier3D
## Runs before native TwoBoneIK3D; a final modifier restores foot orientation.

signal footstep(side: StringName, world_position: Vector3, normal: Vector3)

const FootRelease = preload("res://addons/walkers/foot_release.gd")

var motor: CharacterBody3D
var config: LocomotionConfig
var animator: LocomotionAnimator
var targets: Array[Node3D] = []
var poles: Array[Node3D] = []
var locked: Array[bool] = [false, false]
var anchors: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var desired_basis: Array[Basis] = [Basis.IDENTITY, Basis.IDENTITY]
var actual_feet: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var actual_support_points: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var support_regions: Array[String] = ["sole", "sole"]
var support_local: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _locked_regions: Array[String] = ["", ""]
var _previous_support_local: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _previous_support_materials: Array = [[], []]
var _previous_material_local: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _lock_suspended: Array[bool] = [false, false]
var _lock_release: Array[float] = [0.0, 0.0]
var _obstacle_offsets: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var _previous_facing: Vector3 = Vector3.ZERO
var _steering_stride_scale: float = 1.0
var _steering_stride_velocity: float = 0.0
var _was_contact: Array[bool] = [false, false]
var normals: Array[Vector3] = [Vector3.UP, Vector3.UP]
var contact_weights := Vector2.ONE
var pelvis_offset: float = 0.0
var debug_enabled: bool = false
var _indices: Array[int] = []
var _sole_up: Array[Vector3] = []
var _sole_samples: Dictionary = {}
var _clearance_samples: Dictionary = {}
var _hull_markers: Dictionary = {"Left":[], "Right":[]}
var _bindings: Dictionary = {}
var _obstacle_near: Array[bool] = [false, false]
var _foot_hulls: Array[ConvexPolygonShape3D] = [ConvexPolygonShape3D.new(), ConvexPolygonShape3D.new()]
var hull_contact_count: Array[int] = [0, 0]
var hull_separation: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
var authored_clearances := Vector2.ZERO
var has_authored_clearances := false
var _foot_releases: Array[RefCounted] = [FootRelease.new(),FootRelease.new()]
var _previous_unconstrained: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var _previous_recorded_ankles: Array[Vector3] = [Vector3.ZERO,Vector3.ZERO]
var _release_history_ready := false

func reset_contacts() -> void:
	locked = [false, false]
	anchors = [Vector3.ZERO, Vector3.ZERO]
	_was_contact = [false, false]
	_locked_regions = ["", ""]
	_previous_support_local = [Vector3.ZERO, Vector3.ZERO]
	_previous_support_materials = [[], []]
	_previous_material_local = [Vector3.ZERO, Vector3.ZERO]
	_lock_suspended = [false, false]
	_lock_release = [0.0, 0.0]
	_obstacle_offsets = [Vector3.ZERO, Vector3.ZERO]
	_previous_facing = Vector3.ZERO
	_steering_stride_scale = 1.0
	_steering_stride_velocity = 0.0
	normals = [Vector3.UP, Vector3.UP]
	pelvis_offset = 0.0
	hull_contact_count = [0, 0]
	hull_separation = [Vector3.ZERO, Vector3.ZERO]
	authored_clearances = Vector2.ZERO
	has_authored_clearances = false
	_release_history_ready = false
	_previous_unconstrained = [Vector3.ZERO,Vector3.ZERO]
	_previous_recorded_ankles = [Vector3.ZERO,Vector3.ZERO]
	for release: RefCounted in _foot_releases:
		release.reset()

func setup(body: CharacterBody3D, settings: LocomotionConfig, driver: LocomotionAnimator) -> void:
	motor = body
	config = settings
	animator = driver
	var skeleton := get_skeleton()
	var sole_file := config.sole_samples_file
	if FileAccess.file_exists(sole_file):
		_sole_samples = JSON.parse_string(FileAccess.get_file_as_string(sole_file))
	for i in range(skeleton.get_bone_count()):
		_bindings[skeleton.get_bone_name(i)] = {"index": i, "inverse": skeleton.get_bone_global_rest(i).affine_inverse()}
	_build_clearance_envelope()
	for side: String in ["Left", "Right"]:
		var index := skeleton.find_bone(side + "Foot")
		_indices.append(index)
		_sole_up.append(skeleton.get_bone_global_rest(index).basis.inverse() * Vector3.UP)
		var target := Node3D.new()
		target.name = side + "FootTarget"
		motor.add_child(target)
		targets.append(target)
		var pole := Node3D.new()
		pole.name = side + "KneePole"
		motor.add_child(pole)
		poles.append(pole)

func _build_clearance_envelope() -> void:
	_clearance_samples = _sole_samples.duplicate(true)
	var mesh_instance := motor._find_type(motor.visual, "MeshInstance3D") as MeshInstance3D
	if mesh_instance == null or mesh_instance.skin == null:
		return
	var skeleton := get_skeleton()
	var skin := mesh_instance.skin
	var unique: Dictionary = {}
	for surface in range(mesh_instance.mesh.get_surface_count()):
		var arrays := mesh_instance.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var influence_count := weights.size() / vertices.size()
		for index in range(vertices.size()):
			var vertex := vertices[index]
			if vertex.y > config.character_height * .073:
				continue
			var bindings: Array[Dictionary] = []
			var side_weights := Vector2.ZERO
			for slot in range(influence_count):
				var influence := index * influence_count + slot
				if weights[influence] <= .00001:
					continue
				var bind: int = bones[influence]
				var bone := skeleton.find_bone(skin.get_bind_name(bind))
				if bone < 0:
					bone = skin.get_bind_bone(bind)
				if bone < 0:
					continue
				var name := skeleton.get_bone_name(bone)
				if name.begins_with("Left"):
					side_weights.x += weights[influence]
				elif name.begins_with("Right"):
					side_weights.y += weights[influence]
				bindings.append({"bone":bone, "position":skin.get_bind_pose(bind) * vertex, "weight":weights[influence]})
			var side := "Left" if side_weights.x > side_weights.y else "Right"
			# Coincident vertices with different weights can separate during
			# deformation. Deduplicate only identical material bindings.
			var key := side + var_to_bytes(bindings).hex_encode()
			if not unique.has(key):
				_hull_markers[side].append({"bindings":bindings})
				unique[key] = true
	_prune_rigid_hull_markers()

func _prune_rigid_hull_markers() -> void:
	# Vertices driven by one bone undergo the same affine transform. Removing
	# interior vertices from their local convex hull therefore preserves the
	# deformed envelope, including toe articulation. The engine's hull builder
	# rounds at micrometre scale; only mappings within .05mm are accepted,
	# below the .1mm query margin. Mixed skin weights stay intact.
	for side: String in ["Left", "Right"]:
		var rigid: Dictionary = {}
		var kept: Array = []
		for marker: Dictionary in _hull_markers[side]:
			var bindings: Array = marker.bindings
			if bindings.size() == 1 and float(bindings[0].weight) == 1.0:
				var bone: int = bindings[0].bone
				if not rigid.has(bone):
					rigid[bone] = []
				rigid[bone].append(marker)
			else:
				kept.append(marker)
		for markers: Array in rigid.values():
			if markers.size() < 12:
				kept.append_array(markers)
				continue
			var points := PackedVector3Array()
			var originals: Dictionary = {}
			for marker: Dictionary in markers:
				var point: Vector3 = marker.bindings[0].position
				points.append(point)
				originals[point] = marker
			var shape := ConvexPolygonShape3D.new()
			shape.points = points
			var hull := shape.get_debug_mesh()
			if hull == null or hull.get_surface_count() == 0:
				kept.append_array(markers)
				continue
			var selected: Dictionary = {}
			var exact := true
			for surface in range(hull.get_surface_count()):
				var hull_points: PackedVector3Array = hull.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
				for point: Vector3 in hull_points:
					if not originals.has(point):
						# The engine may reconstruct a hull vertex from its face
						# planes. Resolve its small roundoff back to an
						# original vertex; never use a new synthetic skin point.
						var nearest := Vector3.ZERO
						var distance := .00005 * .00005
						for original: Vector3 in originals:
							var candidate := original.distance_squared_to(point)
							if candidate < distance:
								distance = candidate
								nearest = original
						if distance < .00005 * .00005:
							point = nearest
						else:
							exact = false
							break
					selected[point] = originals[point]
			# Degenerate geometry or a hull implementation that moves vertices
			# falls back to the unpruned originals rather than losing coverage.
			if exact and not selected.is_empty():
				kept.append_array(selected.values())
			else:
				kept.append_array(markers)
		_hull_markers[side] = kept

func _skin_clearance_marker(marker: Dictionary, bone_poses: Array[Transform3D] = []) -> Vector3:
	var skeleton: Skeleton3D
	if bone_poses.is_empty():
		skeleton = get_skeleton()
	var skinned := Vector3.ZERO
	if marker.has("bindings"):
		for binding: Dictionary in marker.bindings:
			var pose: Transform3D = bone_poses[binding.bone] if not bone_poses.is_empty() else skeleton.get_bone_global_pose(binding.bone)
			skinned += (pose * binding.position) * float(binding.weight)
	else:
		var p: Array = marker.position
		var rest_position := Vector3(p[0], p[1], p[2])
		for influence: Array in marker.weights:
			var binding: Dictionary = _bindings[influence[0]]
			var pose: Transform3D = bone_poses[binding.index] if not bone_poses.is_empty() else skeleton.get_bone_global_pose(binding.index)
			skinned += (pose * (binding.inverse * rest_position)) * float(influence[1])
	return skinned

func ray_floor(position: Vector3, above: float = 0.4, below: float = 0.5) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(position + Vector3.UP * above, position - Vector3.UP * below, motor.collision_mask, [motor.get_rid()])
	return motor.get_world_3d().direct_space_state.intersect_ray(query)

func _reachable_floor(hit: Dictionary) -> bool:
	if hit.is_empty():
		return false
	var continuous_slope: bool = hit.normal.y < .999 and hit.normal.y > cos(deg_to_rad(config.max_slope_degrees + .5))
	return continuous_slope or hit.position.y - motor.global_position.y <= config.step_height + .06

func capture_authored_clearance() -> void:
	# Called after AnimationTree evaluation, before posture/grounding/leg IK.
	# Use the real imported skin envelope, including shin and toe deformation;
	# an ankle offset alone is not the sole's height at subframe sample times.
	has_authored_clearances = false
	if not config.inertial_foot_targets or animator.foot_targets.size() != 2:
		return
	var skeleton := get_skeleton()
	var poses: Array[Transform3D] = []
	for bone in range(skeleton.get_bone_count()):
		poses.append(skeleton.get_bone_global_pose(bone))
	for i in range(2):
		var side := "Left" if i == 0 else "Right"
		var source: Transform3D = poses[_indices[i]]
		var target: Transform3D = animator.foot_targets[i]
		var rotation := target.basis*source.basis.inverse()
		var minimum := INF
		for marker: Dictionary in _hull_markers[side]:
			var point := target.origin+rotation*(_skin_clearance_marker(marker,poses)-source.origin)
			minimum = minf(minimum,(skeleton.global_basis*point).y)
		if not is_finite(minimum):
			return
		authored_clearances[i] = maxf(minimum,0.0)
	has_authored_clearances = true

func _reference_foot_clearance(side: int) -> float:
	# Interpolated metadata is a fallback. Taking its maximum with the actual
	# skin can release a planted foot early when the interpolated support point
	# sits fractions of a millimetre above that skin at a subframe sample.
	return authored_clearances[side] if has_authored_clearances else animator.foot_clearance[side]*get_skeleton().global_basis.y.length()

func _desired_foot_clearance(side: int) -> float:
	if not config.inertial_foot_targets or animator.foot_targets.size() != 2:
		return 0.0
	var height := _reference_foot_clearance(side)
	if config.stride_warp_enabled:
		var swing := 1.0-clampf(animator.contacts[side],0.0,1.0)
		height = LocomotionStrideWarp.warp_swing_height(height,animator.effective_stride_scale,swing)
	return maxf(height,0.0)

func _source_is_contacting(side: int) -> bool:
	# The shared contact clock can end support while a departing toe is still
	# within the skin-proximity tolerance. Geometry may reject a planned touch,
	# but must not manufacture an extra contact after an explicit toe-off.
	if animator.contact_states.size() == 2 and not animator.is_contacting(side):
		return false
	return _reference_foot_clearance(side) <= .002 if has_authored_clearances else animator.is_contacting(side)

func _previous_sole_is_airborne(side: int) -> bool:
	# A reach-limited foot may lift and land again inside one authored contact
	# interval. Only real skin separation permits a fresh anchor in that case.
	var recorder: SkeletonModifier3D = motor.get("pose_recorder")
	if recorder == null or recorder.final_pose.size() != get_skeleton().get_bone_count():
		return false
	var minimum := INF
	var samples: Array = _clearance_samples.get("Left" if side == 0 else "Right",[])
	for marker: Dictionary in samples:
		var point: Vector3 = recorder.final_world_transform*_skin_clearance_marker(marker,recorder.final_pose)
		var hit := ray_floor(point,.35,.35)
		if _reachable_floor(hit):
			minimum = minf(minimum,point.y-hit.position.y)
	return is_finite(minimum) and minimum > .002

func refine_from_skinned_soles() -> void:
	# A second solve accounts for skin weights shared with the shin, which a
	# rigid-foot prediction cannot capture on stairs and steep surfaces.
	var skeleton := get_skeleton()
	var bone_poses: Array[Transform3D] = []
	for bone in range(skeleton.get_bone_count()):
		bone_poses.append(skeleton.get_bone_global_pose(bone))
	for i in range(2):
		var side := "Left" if i == 0 else "Right"
		var clearance := _desired_foot_clearance(i)
		var lift := 0.0
		var wall_push := Vector3.ZERO
		var hull_points := PackedVector3Array()
		for marker: Dictionary in _hull_markers[side]:
			var skinned := _skin_clearance_marker(marker, bone_poses)
			var world := skeleton.global_transform * skinned
			var hit := ray_floor(world, .35, .35)
			if _reachable_floor(hit):
				lift = maxf(lift, hit.position.y + .0001 + clearance - world.y)
			# A trailing foot can remain beside an obstacle after the capsule has
			# turned away. Check each footprint even when forward motion is free.
			var from := Vector3(motor.global_position.x, world.y, motor.global_position.z)
			var query := PhysicsRayQueryParameters3D.create(from, world, motor.collision_mask, [motor.get_rid()])
			var wall := motor.get_world_3d().direct_space_state.intersect_ray(query)
			if not wall.is_empty() and absf(wall.normal.y) < .5:
				if _blocks_foot_from_side(world, wall.normal):
					var push: Vector3 = wall.normal * maxf(0.0, .022 - (world - wall.position).dot(wall.normal))
					if push.length_squared() > wall_push.length_squared():
						wall_push = push
		targets[i].global_position.y += minf(lift, .20)
		targets[i].global_position += wall_push.limit_length(.40)
		# Point rays alone cannot see an upper heel clipping a narrow tread
		# edge between samples. The convex envelope is rebuilt from the actual
		# deformed skin, so the toe bend and authored foot roll remain intact.
		for marker: Dictionary in _hull_markers[side]:
			hull_points.append(_skin_clearance_marker(marker, bone_poses))
		if hull_points.size() >= 4:
			_foot_hulls[i].points = hull_points
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = _foot_hulls[i]
			query.transform = skeleton.global_transform
			query.collision_mask = motor.collision_mask
			query.exclude = [motor.get_rid()]
			query.margin = .0001
			var contacts := motor.get_world_3d().direct_space_state.collide_shape(query, 16)
			hull_contact_count[i] += contacts.size() / 2
			var separation := Vector3.ZERO
			for contact in range(0, contacts.size(), 2):
				var difference: Vector3 = contacts[contact + 1] - contacts[contact]
				if difference.length_squared() <= .0000000001:
					continue
				var normal := difference.normalized()
				separation += normal * maxf(0.0, difference.length() - separation.dot(normal))
			# The ray corrections above and the shape query describe the same
			# current skin. Add only the separation they have not already applied.
			var applied := Vector3.UP * minf(lift, .20) + wall_push.limit_length(.40)
			if separation.length_squared() > hull_separation[i].length_squared():
				hull_separation[i] = separation
			if separation.length_squared() > .00000001:
				var normal := separation.normalized()
				targets[i].global_position += normal * maxf(0.0, separation.length() - applied.dot(normal))
		if wall_push.length() > .02:
			locked[i] = false
			_lock_suspended[i] = true
			_lock_release[i] = 0.0

func _process_modification_with_delta(delta: float) -> void:
	if not is_instance_valid(motor) or _indices.size() != 2:
		return
	var skeleton := get_skeleton()
	hull_contact_count = [0, 0]
	hull_separation = [Vector3.ZERO, Vector3.ZERO]
	var skeleton_world := skeleton.global_transform
	var facing := skeleton_world.basis.z.normalized()
	var yaw_rate := 0.0
	if delta > 0.0 and _previous_facing.length_squared() > .5:
		yaw_rate = absf(atan2(_previous_facing.cross(facing).y, _previous_facing.dot(facing))) / delta
	_previous_facing = facing
	var sharp_turn := yaw_rate > 2.5
	# Obstacle avoidance owns recovery beside a wall. Reacquiring the incoming
	# clip's anchor there can teleport an airborne, fully extended leg sideways.
	var can_reanchor: bool = not motor.get("movement_blocked") and not sharp_turn
	# Fast pivots use compact stepping. A full forward stride aimed through a
	# nearby wall otherwise needs a lateral correction across the opposite leg.
	var steering_target := .25 if sharp_turn else 1.0
	var steering_decay := LocomotionFootInertializer.decay(Vector3(_steering_stride_scale-steering_target,0,0),Vector3(_steering_stride_velocity,0,0),delta,.32)
	_steering_stride_scale = steering_target+steering_decay[0].x
	_steering_stride_velocity = steering_decay[1].x
	var raw: Array[Transform3D] = []
	var hits: Array[Dictionary] = []
	var desired_pelvis := 0.0
	var grounded: bool = motor.is_on_floor() or motor.get("step_active") == true
	for i in range(2):
		var pose := skeleton_world * skeleton.get_bone_global_pose(_indices[i])
		if animator.foot_targets.size() == 2:
			pose = skeleton_world * animator.foot_targets[i]
		var local_foot := skeleton_world.affine_inverse() * pose.origin
		var local_hips := skeleton.get_bone_global_pose(skeleton.find_bone("Hips")).origin
		pose.origin += skeleton_world.basis.z * (local_foot.z - local_hips.z) * (animator.effective_stride_scale * _steering_stride_scale - 1.0)
		raw.append(pose)
		var authored_support := pose.origin + pose.basis * _support_offset(i, animator.support_regions[i])
		var hit := ray_floor(authored_support)
		if not _reachable_floor(hit):
			hit = {}
		if config.stride_warp_enabled and not hit.is_empty() and animator.state != &"Idle":
			# Scale only positive swing clearance. Contact confidence makes the
			# change continuous at the authored heel/toe roll, before final skin IK.
			var lift := maxf(authored_support.y - hit.position.y, 0.0)
			var swing := 1.0 - clampf(animator.contacts[i], 0.0, 1.0)
			pose.origin.y -= lift-LocomotionStrideWarp.warp_swing_height(lift,animator.effective_stride_scale,swing)
			raw[i] = pose
		hits.append(hit)
		if grounded and not hit.is_empty() and animator.contacts[i] > .5 and _terrain_differs_from_authored_plane(hit):
			var offset := _support_offset(i, animator.support_regions[i])
			var support := pose.origin + pose.basis * offset
			var difference: float = hit.position.y - support.y
			desired_pelvis = minf(desired_pelvis, difference)
	desired_pelvis = clampf(desired_pelvis, -config.pelvis_limit, config.pelvis_limit)
	pelvis_offset = lerpf(pelvis_offset, desired_pelvis, 1.0 - exp(-config.grounding_speed * delta))
	var hips := skeleton.find_bone("Hips")
	var hip_pose := skeleton.get_bone_global_pose(hips)
	hip_pose.origin += skeleton_world.basis.inverse() * (Vector3.UP * pelvis_offset)
	skeleton.set_bone_global_pose(hips, hip_pose)
	contact_weights = animator.contacts
	var bone_poses: Array[Transform3D] = []
	for bone in range(skeleton.get_bone_count()):
		bone_poses.append(skeleton.get_bone_global_pose(bone))
	for i in range(2):
		var pose := raw[i]
		var hit := hits[i]
		var weight: float = contact_weights[i] if grounded and not hit.is_empty() else 0.0
		var corrected := pose.origin + Vector3.UP * pelvis_offset
		var basis := pose.basis
		support_regions[i] = animator.support_regions[i]
		support_local[i] = _support_offset(i, support_regions[i])
		var continuous_support := animator.support_offsets.size() == 2
		var explicit_contact := animator.contact_states.size() == 2
		var source_contact := _source_is_contacting(i)
		var contact_ended: bool = not source_contact if (has_authored_clearances or explicit_contact) else weight < .2
		var unconstrained := corrected
		var previous_actual := unconstrained
		var recorder: SkeletonModifier3D = motor.get("pose_recorder")
		if recorder != null and recorder.final_pose.size() == skeleton.get_bone_count():
			previous_actual = recorder.final_world_transform*recorder.final_pose[_indices[i]].origin
		if not can_reanchor or _obstacle_near[i]:
			_foot_releases[i].reset()
		elif locked[i] and (contact_ended or not config.foot_lock) and _release_history_ready and delta > 0.0:
			var actual_velocity := (previous_actual-_previous_recorded_ankles[i])/delta
			var incoming_velocity := (unconstrained-_previous_unconstrained[i])/delta
			_foot_releases[i].release_from(previous_actual.slide(Vector3.UP),actual_velocity.slide(Vector3.UP),
				_previous_unconstrained[i].slide(Vector3.UP),incoming_velocity.slide(Vector3.UP))
		var release_offset: Vector3 = _foot_releases[i].advance(delta,config.foot_release_duration)
		# A returning foot plants at its current displayed horizontal position,
		# rather than snapping back to the uncorrected clip before reacquiring.
		if config.foot_lock and not locked[i] and source_contact and not _lock_suspended[i] and release_offset.length_squared() > .00000001:
			hit = ray_floor(corrected+basis*support_local[i]+release_offset)
			if not _reachable_floor(hit):
				hit = {}
			weight = contact_weights[i] if grounded and not hit.is_empty() else 0.0
		var on_contact := source_contact and grounded and not hit.is_empty() and (continuous_support or support_regions[i] != "air")
		# A transition may retain the outgoing swing even though its incoming
		# clip has landed. Do not pin or announce a foot that is still airborne.
		on_contact = on_contact and _desired_foot_clearance(i) <= .002
		if on_contact and not _was_contact[i] and animator.state != &"Idle":
			footstep.emit(&"Left" if i == 0 else &"Right", hit.position, hit.normal)
		# Separate onset and release thresholds: a blend may dip below the onset
		# threshold while the same foot is still in contact. Do not emit twice.
		if on_contact:
			_was_contact[i] = true
		elif contact_ended or weight <= .2:
			_was_contact[i] = false
		if not config.foot_lock or contact_ended or (not continuous_support and support_regions[i] == "air"):
			locked[i] = false
			_lock_suspended[i] = false
			_lock_release[i] = 0.0
		if _lock_suspended[i] and can_reanchor and _previous_sole_is_airborne(i):
			_lock_suspended[i] = false
			_lock_release[i] = 0.0
		if sharp_turn:
			if locked[i]:
				_lock_release[i] = 1.0
			locked[i] = false
			_lock_suspended[i] = true
		if weight > 0.01 or (config.foot_lock and on_contact):
			normals[i] = hit.normal
			# Rotate the authored pose by the terrain slope, preserving heel/toe roll.
			var slope := Quaternion(Vector3.UP, normals[i])
			basis = Basis(Quaternion.IDENTITY.slerp(slope, weight)) * basis
			var source_support := corrected + basis * support_local[i]
			var floor_target: Vector3 = hit.position
			if (locked[i] or _lock_release[i] > 0.0) and continuous_support:
				# A rolling contact migrates over the floor. Advance only by the
				# local support-point change, preserving the previous support pivot
				# during authored ankle rotation. Body/ankle translation is excluded.
				var deformation := Vector3.ZERO
				if animator.support_materials.size() == 2 and not _previous_support_materials[i].is_empty():
					# Toe bending moves a fixed skin point relative to the ankle.
					# That movement must be compensated, not counted as the contact
					# rolling onto a different point of the sole.
					deformation = _material_local(i, _previous_support_materials[i]) - _previous_material_local[i]
				var rolling := basis * (support_local[i] - _previous_support_local[i] - deformation)
				anchors[i] += rolling.slide(normals[i])
			if locked[i] and not continuous_support and _locked_regions[i] != support_regions[i]:
				locked[i] = false
			if locked[i] and source_support.distance_to(anchors[i]) > config.foot_correction_limit:
				# A collision slide can carry the body past a planted leg's reach.
				# Release gradually and wait for the next contact before anchoring;
				# reacquiring now would teleport the same planted foot to a new point.
				locked[i] = false
				var separated := can_reanchor and _previous_sole_is_airborne(i)
				_lock_suspended[i] = not separated
				_lock_release[i] = 0.0 if separated else 1.0
			if config.foot_lock and on_contact and not locked[i] and not _lock_suspended[i]:
				anchors[i] = hit.position
				locked[i] = true
				_locked_regions[i] = support_regions[i]
			if locked[i]:
				floor_target = anchors[i]
			elif _lock_release[i] > 0.0:
				var r := _lock_release[i]
				var release_weight := r * r * r * (10.0 + r * (-15.0 + 6.0 * r))
				floor_target = hit.position.lerp(anchors[i], release_weight)
				_lock_release[i] = maxf(0.0, r - delta / .12)
			var support_correction := floor_target - source_support
			if not _terrain_differs_from_authored_plane(hit):
				# A near-straight authored support leg can lose all its flexion
				# when an otherwise harmless 1–2mm contact tolerance is forced to
				# zero. Preserve that clearance and solve horizontal slip only.
				support_correction.y = maxf(0.0, support_correction.y)
			var correction := support_correction.limit_length(config.foot_correction_limit)
			# Physical contact pins the planar material even when the artist's
			# terrain-IK confidence is fading for toe-off. Never repin each tick.
			var planar_weight := 1.0 if locked[i] else weight
			corrected += Vector3(correction.x*planar_weight,correction.y*weight,correction.z*planar_weight)
		if locked[i]:
			_foot_releases[i].reset()
		else:
			corrected += release_offset
		_previous_unconstrained[i] = unconstrained
		_previous_recorded_ankles[i] = previous_actual
		# Retract the foot before a wall or an over-height riser. Legal low
		# steps continue through sole clearance instead of being treated as walls.
		var forward := skeleton_world.basis.z.normalized()
		var from := Vector3(motor.global_position.x, corrected.y + .035, motor.global_position.z)
		var query := PhysicsRayQueryParameters3D.create(from, corrected + forward * .25 + Vector3.UP * .035, motor.collision_mask, [motor.get_rid()])
		var obstacle := motor.get_world_3d().direct_space_state.intersect_ray(query)
		var wall_correction := Vector3.ZERO
		_obstacle_near[i] = not obstacle.is_empty() and absf(obstacle.normal.y) < .5
		if not obstacle.is_empty() and absf(obstacle.normal.y) < .5:
			if _blocks_foot_from_side(corrected + forward * .25, obstacle.normal):
				# Correct only the wall-normal distance. Copying the ray's hit
				# position also overwrites tangential travel and snaps the foot
				# along the face when a corner changes which ray first intersects.
				wall_correction = obstacle.normal * maxf(0.0, .25 - (corrected - obstacle.position).dot(obstacle.normal))
				locked[i] = false
				_lock_suspended[i] = true
				_lock_release[i] = 0.0
		var obstacle_offset := _obstacle_offsets[i].lerp(wall_correction, 1.0 - exp(-config.grounding_speed * delta))
		if wall_correction.length_squared() > .000001:
			# Enforce new clearance immediately, while releasing old clearance
			# smoothly when a ray clears a corner. Releasing an unnecessary offset
			# is safe; interpolating into a newly detected wall would penetrate it.
			var normal := wall_correction.normalized()
			obstacle_offset += normal * maxf(0.0, wall_correction.length() - obstacle_offset.dot(normal))
		_obstacle_offsets[i] = obstacle_offset
		corrected += obstacle_offset
		# Predict the skinned sole after foot alignment. This preserves clearance
		# even when the toe articulation changes the ankle-to-ground distance.
		var side_name := "Left" if i == 0 else "Right"
		var source_foot := skeleton_world * skeleton.get_bone_global_pose(_indices[i])
		var rotation_delta := basis * source_foot.basis.inverse()
		var lift := -INF
		for marker: Dictionary in _clearance_samples.get(side_name, []):
			var skinned := _skin_clearance_marker(marker, bone_poses)
			var world := corrected + rotation_delta * (skeleton_world * skinned - source_foot.origin)
			var sole_hit := ray_floor(world, .32, .32)
			if _reachable_floor(sole_hit):
				lift = maxf(lift, sole_hit.position.y + .0001 + _desired_foot_clearance(i) - world.y)
		if is_finite(lift):
			# On the authored plane clearance may raise a penetrated skin point,
			# but must not pull an intentionally raised ankle/toe pose down again.
			var minimum_lift := -.15 if not hit.is_empty() and _terrain_differs_from_authored_plane(hit) else 0.0
			corrected.y += clampf(lift, minimum_lift, config.foot_correction_limit) * (1.0 if lift > 0 else weight)
		_previous_support_local[i] = support_local[i]
		if animator.support_materials.size() == 2:
			_previous_support_materials[i] = animator.support_materials[i]
			_previous_material_local[i] = _material_local(i, animator.support_materials[i])
		else:
			_previous_support_materials[i] = []
		desired_basis[i] = basis
		targets[i].global_transform = Transform3D(basis, corrected)
		var side := "Left" if i == 0 else "Right"
		var knee: Vector3 = skeleton_world * skeleton.get_bone_global_pose(skeleton.find_bone(side + "LowerLeg")).origin
		poles[i].global_position = knee + motor.get_node("Visual").global_basis.z * 0.6
	# A zero-delta reset evaluates the new skeleton before the pose recorder
	# has replaced its old world transform. Never differentiate that stale
	# sample across a teleport; the first positive tick establishes history.
	_release_history_ready = delta > 0.0

func _terrain_differs_from_authored_plane(hit: Dictionary) -> bool:
	# The clip already solves its body over a horizontal plane at motor height.
	# Do not turn its rocker clearance into another global pelvis compression.
	return hit.normal.y < .9999 or absf(hit.position.y - motor.global_position.y) > .006

func _material_local(index: int, material: Array) -> Vector3:
	var skeleton := get_skeleton()
	var position := Vector3.ZERO
	for binding: Dictionary in material:
		var bone: int = _bindings[String(binding.bone)].index
		var pose := skeleton.get_bone_global_pose(bone)
		var local_position: Vector3 = binding.position
		if animator.metadata.get("support_material_space", "bone_local") == "rest_skeleton":
			# Humanoid retargeting may reorient imported bone rest axes. Keep
			# bindings in rest-skeleton space and resolve against the actual rest.
			var inverse: Transform3D = _bindings[String(binding.bone)].inverse
			local_position = inverse.basis * local_position + inverse.origin * float(binding.weight)
		position += pose.basis * local_position + pose.origin * float(binding.weight)
	return skeleton.get_bone_global_pose(_indices[index]).affine_inverse() * position


func _support_offset(index: int, region: String) -> Vector3:
	if animator.support_offsets.size() == 2:
		return get_skeleton().get_bone_global_rest(_indices[index]).basis.inverse() * animator.support_offsets[index]
	var side := "Left" if index == 0 else "Right"
	var points: Dictionary = animator.metadata.get("support_points", {}).get(side, {})
	if points.is_empty():
		return get_skeleton().get_bone_global_rest(_indices[index]).basis.inverse() * Vector3(0, -config.sole_height, 0)
	var point: Array = points.get(region, points["sole"])
	var offset := Vector3(point[0], point[1], point[2])
	if region == "sole":
		# Flat support describes the heel/forefoot ground plane, not the raised
		# skin under the arch. Grounding the arch would sink the pelvis and then
		# sole-clearance would raise the foot, bending the knee twice.
		offset.y = -config.sole_height
	return get_skeleton().get_bone_global_rest(_indices[index]).basis.inverse() * offset

func _tall_wall_toward(position_value: Vector3) -> bool:
	# Start outside colliders at body centre. A downward ray starting inside a
	# tall wall can hit the floor below and incorrectly classify it as a low step.
	var height := motor.global_position.y + config.step_height + .025
	var from := Vector3(motor.global_position.x, height, motor.global_position.z)
	var toward := Vector3(position_value.x, height, position_value.z)
	var query := PhysicsRayQueryParameters3D.create(from, toward, motor.collision_mask, [motor.get_rid()])
	var hit := motor.get_world_3d().direct_space_state.intersect_ray(query)
	return not hit.is_empty() and absf(hit.normal.y) < .5

func _blocks_foot_from_side(position_value: Vector3, normal: Vector3) -> bool:
	var travel := Vector3(motor.actual_velocity.x, 0, motor.actual_velocity.z)
	# A low tread is traversable from its front. While the capsule slides along
	# its side, however, do not let a foot enter that tread and then snap back
	# when the next, taller riser becomes the first ray hit.
	var side_slide: bool = motor.get("movement_blocked") == true and travel.length() > .08 and absf(normal.dot(travel.normalized())) < .5
	return side_slide or _tall_wall_toward(position_value)
