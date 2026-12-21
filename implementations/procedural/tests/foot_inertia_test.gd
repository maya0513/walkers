extends SceneTree

func feet(time: float, offset: float, speed: float, rotation_offset: float) -> Array[Transform3D]:
	var pose := Transform3D(Basis(Vector3.UP,.2*time+rotation_offset),Vector3(offset+speed*time,.1,.2))
	return [pose,pose.translated(Vector3(.15,0,0))]

func simulate(rate: int) -> Array[Transform3D]:
	var solver := LocomotionFootInertializer.new()
	var dt := 1.0/rate
	for i in range(rate+1):
		var t := float(i)*dt
		solver.evaluate(feet(t,0,1,0),feet(t-dt,0,1,0),dt,.12)
	solver.transition()
	var result: Array[Transform3D]
	for i in range(1,rate+1):
		var t := float(i)*dt
		result = solver.evaluate(feet(t,1.2,-.3,.6),feet(t-dt,1.2,-.3,.6),dt,.12)
	return result

func _initialize() -> void:
	var failures: Array[String] = []
	var x := Vector3(.1,.03,-.12)
	var v := Vector3(.5,-.3,.02)
	var one := LocomotionFootInertializer.decay(x,v,1.0/30,.12)
	var two := LocomotionFootInertializer.decay(x,v,1.0/60,.12)
	two = LocomotionFootInertializer.decay(two[0],two[1],1.0/60,.12)
	if one[0].distance_to(two[0]) > .000001 or one[1].distance_to(two[1]) > .000001:
		failures.append("Decay depends on timestep partition")
	var q := Quaternion(Vector3.UP,2.8)
	if LocomotionFootInertializer.rotation_vector(q).distance_to(LocomotionFootInertializer.rotation_vector(-q)) > .000001:
		failures.append("Quaternion sign changed the rotation path")
	var solver := LocomotionFootInertializer.new()
	for i in range(101):
		var t := i*.01
		solver.evaluate(feet(t,0,1,0),feet(t-.01,0,1,0),.01,.12)
	solver.transition()
	var tiny := .0001
	var first := solver.evaluate(feet(tiny,1.2,-.3,.6),feet(0,1.2,-.3,.6),tiny,.12)
	var initial_speed := (first[0].origin.x-1.0)/tiny
	if absf(initial_speed-1.0) > .03:
		failures.append("Transition lost the outgoing velocity or froze its first pose")
	var mixed_axis := LocomotionFootInertializer.new()
	var outgoing: Array[Transform3D] = [Transform3D(Basis(Vector3.UP,1.1),Vector3.ZERO),Transform3D(Basis(Vector3.RIGHT,.7),Vector3.ZERO)]
	for i in range(5):
		mixed_axis.evaluate(outgoing,outgoing,.01,.12)
	mixed_axis.transition()
	var previous_incoming: Array[Transform3D] = [Transform3D.IDENTITY,Transform3D.IDENTITY]
	var current_incoming: Array[Transform3D] = [Transform3D(Basis(Vector3.RIGHT,tiny),Vector3.ZERO),Transform3D(Basis(Vector3.UP,tiny),Vector3.ZERO)]
	var mixed_result := mixed_axis.evaluate(current_incoming,previous_incoming,tiny,.12)
	var mixed_axis_speed := 0.0
	for i in range(2):
		mixed_axis_speed = maxf(mixed_axis_speed,LocomotionFootInertializer.rotation_vector(mixed_result[i].basis.get_rotation_quaternion()*outgoing[i].basis.get_rotation_quaternion().inverse()).length()/tiny)
	if mixed_axis_speed > .1:
		failures.append("Noncommuting rotation entry lost the outgoing angular velocity")
	var release := preload("res://addons/walkers/foot_release.gd").new()
	var previous_actual := Vector3(.12,0,.12)
	var previous_speed := Vector3(.1,0,-.2)
	var incoming_speed := Vector3(-.3,0,.5)
	release.release_from(previous_actual,previous_speed,Vector3.ZERO,incoming_speed)
	var release_position: Vector3 = incoming_speed*tiny+release.advance(tiny,.18)
	var release_speed_error := ((release_position-previous_actual)/tiny-previous_speed).length()
	if release_speed_error > .02:
		failures.append("Lock release lost its outgoing planar velocity")
	release.reset()
	if release.advance(.016,.18) != Vector3.ZERO:
		failures.append("Lock release reset retained an offset")
	var lift_solver := LocomotionFootInertializer.new()
	for i in range(101):
		var t := i*.01
		lift_solver.evaluate(feet(t,0,1,0),feet(t-.01,0,1,0),.01,.12,Vector2(.02+.01*t,.04),Vector2(.02+.01*(t-.01),.04))
	lift_solver.transition()
	lift_solver.evaluate(feet(tiny,1.2,-.3,.6),feet(0,1.2,-.3,.6),tiny,.12,Vector2(.15,.1),Vector2(.15,.1))
	var initial_lift_speed := (lift_solver.clearance.x-.03)/tiny
	if absf(initial_lift_speed-.01) > .01 or absf(lift_solver.clearance.y-.04) > .00001:
		failures.append("Foot clearance jumped or lost its outgoing velocity")
	for i in range(120):
		lift_solver.evaluate(feet(0,0,0,0),feet(0,0,0,0),1.0/120,.12,Vector2.ZERO,Vector2.ZERO)
		if lift_solver.clearance.x < 0 or lift_solver.clearance.y < 0 or not lift_solver.clearance.is_finite():
			failures.append("Foot clearance became negative or non-finite")
	var endpoints: Dictionary = {}
	var reference := simulate(120)
	var max_error := 0.0
	for rate in [30,60,120]:
		var result := simulate(rate)
		var error := result[0].origin.distance_to(reference[0].origin)
		max_error = maxf(max_error,error)
		endpoints[str(rate)] = error
		if error > .00005 or absf(result[0].basis.get_rotation_quaternion().length()-1) > .000001:
			failures.append("Inertial foot target changes with frame rate")
	solver.reset()
	var reset := solver.evaluate(feet(0,3,0,0),feet(0,3,0,0),.016,.12)
	if reset[0].origin.distance_to(Vector3(3,.1,.2)) > .000001:
		failures.append("Reset retained a transition offset")
	var report := {"status":"pass" if failures.is_empty() else "fail","scope":"critical-damping composition, quaternion sign, C1 entry, rate and reset contracts",
		"initial_transition_speed_mps":initial_speed,"expected_initial_speed_mps":1.0,"rate_endpoint_errors_m":endpoints,
		"initial_clearance_speed_mps":initial_lift_speed,"expected_clearance_speed_mps":.01,
		"noncommuting_entry_angular_speed_radps":mixed_axis_speed,"expected_noncommuting_entry_angular_speed_radps":0.0,
		"lock_release_entry_velocity_error_mps":release_speed_error,
		"maximum_rate_endpoint_error_m":max_error,"failures":failures}
	FileAccess.open("res://reports/foot_inertia_contract.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
	print("FOOT_INERTIA_COMPLETE ",report)
	quit(0 if failures.is_empty() else 1)
