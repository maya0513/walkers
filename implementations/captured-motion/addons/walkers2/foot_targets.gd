extends SkeletonModifier3D
## Supplies terrain targets to Godot's native TwoBoneIK3D solvers.
## This node does not solve joint angles or generate a walking cycle.

var actor: CharacterBody3D
var sk: Skeleton3D
var legs: Array[Dictionary] = []
var _hip_drop := 0.0
var debug_samples: Array[Dictionary] = []

func setup() -> void:
	sk = get_parent() as Skeleton3D
	for side: String in ["Left", "Right"]:
		var target := Node3D.new()
		target.name = side+"FootTarget"
		sk.add_child(target)
		var pole := Node3D.new()
		pole.name = side+"KneePole"
		sk.add_child(pole)
		var ik := TwoBoneIK3D.new()
		ik.name = side+"LegIK"
		sk.add_child(ik)
		ik.set_setting_count(1)
		ik.set_root_bone_name(0, side+"UpperLeg")
		ik.set_middle_bone_name(0, side+"LowerLeg")
		ik.set_end_bone_name(0, side+"Foot")
		ik.set_target_node(0, ik.get_path_to(target))
		ik.set_pole_node(0, ik.get_path_to(pole))
		var rotate := CopyTransformModifier3D.new()
		rotate.name = side+"FootRotation"
		sk.add_child(rotate)
		rotate.set_setting_count(1)
		rotate.set_apply_bone_name(0, side+"Foot")
		rotate.set_reference_type(0, BoneConstraint3D.REFERENCE_TYPE_NODE)
		rotate.set_reference_node(0, rotate.get_path_to(target))
		rotate.set_copy_flags(0, CopyTransformModifier3D.TRANSFORM_FLAG_ROTATION)
		rotate.set_relative(0, false)
		rotate.set_additive(0, false)
		var markers: Dictionary = actor.motion_data.feet[side]
		legs.append({"side": side, "foot": sk.find_bone(side+"Foot"), "toe": sk.find_bone(side+"Toes"),
			"upper": sk.find_bone(side+"UpperLeg"), "knee": sk.find_bone(side+"LowerLeg"),
			"target": target, "pole": pole, "ik": ik, "rotate": rotate,
			"heel_marker": Vector3(markers.heel[0], markers.heel[1], markers.heel[2]),
			"toe_marker": Vector3(markers.toe[0], markers.toe[1], markers.toe[2]),
			"locked": false, "anchor": Vector3.ZERO, "anchor_toe": false,
			"support": _sole_shapes(actor.motion_data.soles[side])})

func _sole_shapes(corners: Array) -> Array:
	# Sweep the native sole volumes, including their measured thickness. A
	# tilted curved sole can extend past the bottom plane at a stair edge.
	var groups := {}
	var tops := {}
	for corner: Dictionary in corners:
		if not groups.has(corner.bone):
			groups[corner.bone] = []
			tops[corner.bone] = []
		groups[corner.bone].append(Vector3(corner.point[0],corner.point[1],corner.point[2]))
		tops[corner.bone].append(Vector3(corner.top[0],corner.top[1],corner.top[2]))
	var shapes: Array = []
	for bone: String in groups:
		var p: Array = groups[bone]
		var top: Array = tops[bone]
		var x: Vector3 = (p[2]-p[0]).normalized()
		var z: Vector3 = (p[1]-p[0]).normalized()
		var box := BoxShape3D.new()
		box.size = Vector3(p[0].distance_to(p[2]),maxf(.002,p[0].distance_to(top[0])),p[0].distance_to(p[1]))
		box.margin = .001
		shapes.append({"bone":bone,"shape":box,"local":Transform3D(Basis(x,z.cross(x).normalized(),z),(p[0]+p[3]+top[0]+top[3])*.25)})
	return shapes

func reset_contacts() -> void:
	_hip_drop = 0
	for leg: Dictionary in legs:
		leg.locked = false

func _process_modification_with_delta(delta: float) -> void:
	if legs.is_empty():
		return
	debug_samples.clear()
	var active: bool = actor.config.ik_enabled and actor.grounded
	var turning := String(actor.state).begins_with("Turn")
	# Lock support positions, while retaining the authored foot rotations.
	# A world-yaw lock fights steering and twists planted feet inward.
	var candidates: Array[Dictionary] = []
	var hip_wanted := 0.0
	for leg: Dictionary in legs:
		var foot: Transform3D = sk.get_bone_global_pose(leg.foot)
		var toe: Transform3D = sk.get_bone_global_pose(leg.toe)
		var world_foot := sk.global_transform*foot
		var toe_relative := foot.affine_inverse()*toe
		var heel_world: Vector3 = world_foot*leg.heel_marker
		var toe_world: Vector3 = world_foot*(toe_relative*leg.toe_marker)
		var contact := _contact_weight(leg.side) if active else 0.0
		var heel_hit := _probe(heel_world)
		var toe_hit := _probe(toe_world)
		var hit := heel_hit if not heel_hit.is_empty() else toe_hit
		# A planted foot tests the ground under its world anchor. On a descent,
		# the uncorrected animated foot may already be below the previous tread.
		# Turns retain the anchor through their release ramp. The walking and
		# stopping windows keep their original handoff, to avoid carrying an
		# old stride anchor into a new support interval.
		var release_contact := .05 if turning else .5
		if contact < release_contact:
			leg.locked = false
		if leg.locked:
			var anchor_hit := _probe(leg.anchor)
			if not anchor_hit.is_empty():
				hit = anchor_hit
		var wanted := world_foot
		var has_ground := active and not hit.is_empty()
		if has_ground:
			# Keep the captured roll of the foot while adding the ground's tilt.
			var tilt := Quaternion.IDENTITY.slerp(Quaternion(Vector3.UP, hit.normal), contact)
			wanted.basis = Basis(tilt)*world_foot.basis
			if contact >= 0.5 and not leg.locked:
				var heel_gap: float = heel_world.y-heel_hit.position.y if not heel_hit.is_empty() else INF
				var toe_gap: float = toe_world.y-toe_hit.position.y if not toe_hit.is_empty() else INF
				leg.anchor_toe = toe_gap < heel_gap
				leg.anchor = toe_world if leg.anchor_toe else heel_world
				leg.locked = true
			var support_local: Vector3 = toe_relative*leg.toe_marker if leg.anchor_toe else leg.heel_marker
			var animated_support := wanted*support_local
			var lock_offset: Vector3 = leg.anchor-animated_support
			lock_offset.y = 0
			# Only the annotated support interval is held. The source
			# root motion carries the rest of the heel-to-toe roll naturally.
			if lock_offset.length() > actor.config.foot_lock_distance:
				leg.locked = false
			if leg.locked:
				wanted.origin += lock_offset*(smoothstep(0.05,0.9,contact) if turning else 1.0)
				# A rolling foot changes support from heel to toe. Keeping the old
				# heel anchor while allowing authored yaw made the planted toe slide.
				# Transfer at the current corrected position, without a position jump.
				var corrected_heel: Vector3 = wanted*leg.heel_marker
				var corrected_toe: Vector3 = wanted*(toe_relative*leg.toe_marker)
				var heel_ground := _probe(corrected_heel)
				var toe_ground := _probe(corrected_toe)
				var heel_gap: float = corrected_heel.y-heel_ground.position.y if not heel_ground.is_empty() else INF
				var toe_gap: float = corrected_toe.y-toe_ground.position.y if not toe_ground.is_empty() else INF
				if is_finite(heel_gap) and is_finite(toe_gap) and absf(heel_gap-toe_gap) > .003:
					var prefer_toe := toe_gap < heel_gap
					if prefer_toe != leg.anchor_toe:
						leg.anchor_toe = prefer_toe
						leg.anchor = corrected_toe if prefer_toe else corrected_heel
			# Native convex sweeps cover the sole between rays as well.
			var lift := -INF
			for sole: Dictionary in leg.support:
				var predicted: Transform3D = wanted*(toe_relative if String(sole.bone).ends_with("Toes") else Transform3D.IDENTITY)*sole.local
				var query := PhysicsShapeQueryParameters3D.new()
				query.shape = sole.shape
				query.transform = predicted
				query.transform.origin += Vector3.UP*.65
				query.motion = Vector3.DOWN*1.3
				query.collision_mask = actor.config.ground_mask
				query.exclude = [actor.get_rid()]
				var fraction := actor.get_world_3d().direct_space_state.cast_motion(query)
				if fraction.size() == 2 and fraction[0] < 1.0:
					lift = maxf(lift,.65-1.3*fraction[0]+.005)
			if is_finite(lift):
				wanted.origin.y += clampf(lift, -0.4, 0.4)*(contact if lift < 0 else 1.0)
		else:
			leg.locked = false
		var hip := sk.get_bone_global_pose(leg.upper).origin
		var knee := sk.get_bone_global_pose(leg.knee).origin
		var bend := knee-(hip+foot.origin)*0.5
		var pole := knee+(bend.normalized()*0.5 if bend.length()>0.005 else Vector3(0, 0, 0.5))
		if turning:
			# A nearly straight supporting knee has no reliable bend direction.
			# Give the native solver an explicit forward pole from the authored
			# foot heading instead of amplifying sub-millimetre knee noise.
			var forward := toe.origin-foot.origin
			forward.y = 0
			pole = (hip+foot.origin)*.5+forward.normalized()*.6
		var local_target := sk.global_transform.affine_inverse()*wanted
		if has_ground and contact > 0.5:
			var reach: float = hip.distance_to(knee)+knee.distance_to(foot.origin)
			var horizontal := Vector2(local_target.origin.x-hip.x, local_target.origin.z-hip.z).length()
			var allowed_y := local_target.origin.y+sqrt(maxf(0, reach*reach-horizontal*horizontal))*0.995
			hip_wanted = minf(hip_wanted, allowed_y-hip.y)
		candidates.append({"leg": leg, "target": local_target, "pole": pole, "active": has_ground,
			"contact": contact, "correction": wanted.origin.y-world_foot.origin.y})
	_hip_drop = lerpf(_hip_drop, clampf(hip_wanted, -actor.config.max_hip_drop, 0), 1-exp(-14*delta)) if active else 0.0
	# Moving down must immediately make enough leg reach available; recovery is
	# smoothed so the torso does not bounce when the supporting foot changes.
	_hip_drop = minf(_hip_drop, clampf(hip_wanted, -actor.config.max_hip_drop, 0))
	var hips := sk.find_bone("Hips")
	sk.set_bone_pose_position(hips, sk.get_bone_pose_position(hips)+Vector3.UP*_hip_drop)
	for candidate: Dictionary in candidates:
		var leg: Dictionary = candidate.leg
		leg.target.transform = candidate.target
		leg.pole.position = candidate.pole+Vector3.UP*_hip_drop
		leg.ik.influence = 1.0 if candidate.active else 0.0
		leg.rotate.influence = 1.0 if candidate.active else 0.0
		debug_samples.append({"side": leg.side, "weight": candidate.contact, "correction": candidate.correction})

func _probe(point: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(point+Vector3.UP*0.45, point-Vector3.UP*0.6,
		actor.config.ground_mask, [actor.get_rid()])
	var hit := actor.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty() and hit.normal.dot(Vector3.UP) < cos(deg_to_rad(actor.config.max_slope_degrees+2)):
		return {}
	return hit

func _contact_weight(side: String) -> float:
	if actor.state == &"Idle":
		# An interrupted swing must reach its authored resting pose before it
		# becomes a new support anchor. Pinning the first crossfade frame kept
		# split feet and a lowered pelvis indefinitely after a short input.
		var settling: bool = actor.playback.get_current_node() != &"Idle" or actor.playback.get_fading_from_node() != &""
		return 0.0 if settling or actor._idle_settle_remaining > 0 else 1.0
	var value: float = actor.contact_left if side == "Left" else actor.contact_right
	return clampf(value,0,1)
