extends RefCounted
## Decay a foot lock's positional constraint without losing outgoing velocity.
var offset := Vector3.ZERO
var velocity := Vector3.ZERO

func reset() -> void:
	offset = Vector3.ZERO
	velocity = Vector3.ZERO

func release_from(previous_position: Vector3, previous_velocity: Vector3, previous_reference: Vector3, reference_velocity: Vector3) -> void:
	offset = previous_position-previous_reference
	velocity = previous_velocity-reference_velocity

func advance(delta: float, duration: float) -> Vector3:
	var state := LocomotionFootInertializer.decay(offset,velocity,delta,duration)
	offset = state[0]
	velocity = state[1]
	return offset
