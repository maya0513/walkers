class_name LocomotionFootInertializer
extends RefCounted
## C1 end-effector transitions. Decay position/rotation offsets and their
## velocities; the incoming clip keeps advancing without a frozen first frame.

var initialized := false
var pending := false
var output: Array[Transform3D] = []
var velocity: Array[Vector3] = []
var angular_velocity: Array[Vector3] = []
var position_offset: Array[Vector3] = []
var position_velocity: Array[Vector3] = []
var rotation_offset: Array[Vector3] = []
var rotation_velocity: Array[Vector3] = []
var clearance := Vector2.ZERO
var clearance_velocity := Vector2.ZERO
var clearance_offset := Vector2.ZERO
var clearance_offset_velocity := Vector2.ZERO

func reset() -> void:
	initialized = false
	pending = false
	output.clear()
	velocity.clear()
	angular_velocity.clear()
	position_offset.clear()
	position_velocity.clear()
	rotation_offset.clear()
	rotation_velocity.clear()
	clearance = Vector2.ZERO
	clearance_velocity = Vector2.ZERO
	clearance_offset = Vector2.ZERO
	clearance_offset_velocity = Vector2.ZERO

func transition() -> void:
	pending = true

static func rotation_vector(value: Quaternion) -> Vector3:
	var q := value.normalized()
	if q.w < 0:
		q = -q
	var vector := Vector3(q.x,q.y,q.z)
	var length := vector.length()
	return vector*2.0 if length < .000001 else vector*(2.0*atan2(length,q.w)/length)

static func rotation_from_vector(value: Vector3) -> Quaternion:
	var angle := value.length()
	return Quaternion(value.x*.5,value.y*.5,value.z*.5,1).normalized() if angle < .000001 else Quaternion(value/angle,angle)

static func inverse_left_jacobian(rotation: Vector3, tangent: Vector3) -> Vector3:
	# Exp(r) * incoming rotates the incoming spatial angular velocity. Its
	# log-coordinate derivative is J_left(r)^-1 * (w_out - Exp(r)*w_in).
	var angle := rotation.length()
	var coefficient := 1.0/12.0+angle*angle/720.0 if angle < .001 else (1.0-.5*angle/tan(.5*angle))/(angle*angle)
	return tangent-.5*rotation.cross(tangent)+coefficient*rotation.cross(rotation.cross(tangent))

static func decay(position: Vector3, speed: Vector3, delta: float, duration: float) -> Array[Vector3]:
	# Approximately 91% decay from rest by duration; exact critical damping.
	var rate := 4.0 / maxf(duration,.01)
	var slope := speed + position*rate
	var attenuation := exp(-rate*maxf(delta,0))
	return [(position+slope*delta)*attenuation,(speed-slope*rate*delta)*attenuation]

func evaluate(current: Array[Transform3D], previous: Array[Transform3D], delta: float, duration: float, current_clearance: Vector2 = Vector2.ZERO, previous_clearance: Vector2 = Vector2.ZERO) -> Array[Transform3D]:
	if not initialized or delta <= 0.0:
		reset()
		output = current.duplicate()
		for i in range(current.size()):
			velocity.append(Vector3.ZERO)
			angular_velocity.append(Vector3.ZERO)
			position_offset.append(Vector3.ZERO)
			position_velocity.append(Vector3.ZERO)
			rotation_offset.append(Vector3.ZERO)
			rotation_velocity.append(Vector3.ZERO)
		initialized = true
		clearance = current_clearance
		return output.duplicate()
	var result: Array[Transform3D] = []
	for i in range(current.size()):
		var incoming: Vector3 = (current[i].origin-previous[i].origin)/delta
		var incoming_rotation := rotation_vector(current[i].basis.get_rotation_quaternion()*previous[i].basis.get_rotation_quaternion().inverse())/delta
		if pending:
			position_offset[i] = output[i].origin-previous[i].origin
			position_velocity[i] = velocity[i]-incoming
			rotation_offset[i] = rotation_vector(output[i].basis.get_rotation_quaternion()*previous[i].basis.get_rotation_quaternion().inverse())
			rotation_velocity[i] = inverse_left_jacobian(rotation_offset[i],angular_velocity[i]-rotation_from_vector(rotation_offset[i])*incoming_rotation)
			clearance_offset[i] = clearance[i]-previous_clearance[i]
			clearance_offset_velocity[i] = clearance_velocity[i]-(current_clearance[i]-previous_clearance[i])/delta
		var translation_decay := decay(position_offset[i],position_velocity[i],delta,duration)
		var rotation_decay := decay(rotation_offset[i],rotation_velocity[i],delta,duration)
		position_offset[i] = translation_decay[0]
		position_velocity[i] = translation_decay[1]
		rotation_offset[i] = rotation_decay[0]
		rotation_velocity[i] = rotation_decay[1]
		var lift := decay(Vector3(clearance_offset[i],0,0),Vector3(clearance_offset_velocity[i],0,0),delta,duration)
		clearance_offset[i] = lift[0].x
		clearance_offset_velocity[i] = lift[1].x
		var height := maxf(0,current_clearance[i]+clearance_offset[i])
		clearance_velocity[i] = (height-clearance[i])/delta
		clearance[i] = height
		var pose := current[i]
		pose.origin += position_offset[i]
		var rotation := rotation_from_vector(rotation_offset[i])*current[i].basis.get_rotation_quaternion()
		var basis := Basis(rotation.normalized())
		var scale := current[i].basis.get_scale()
		pose.basis = Basis(basis.x*scale.x,basis.y*scale.y,basis.z*scale.z)
		velocity[i] = (pose.origin-output[i].origin)/delta
		angular_velocity[i] = rotation_vector(pose.basis.get_rotation_quaternion()*output[i].basis.get_rotation_quaternion().inverse())/delta
		result.append(pose)
	output = result
	pending = false
	return result.duplicate()
