extends SceneTree
## Exercise real grounding, floor queries, foot pins and emitted events with
## deliberately conflicting plan/skin observations. No animation is regenerated.
var events: Array[StringName] = []
var failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	var stage: Node3D = load("res://demo/main.tscn").instantiate()
	root.add_child(stage)
	stage.adapter.set_physics_process(false)
	stage.camera_rig.set_process(false)
	var actor: HumanoidMotor = stage.player
	actor.reset_at(Vector3(0,.002,5))
	for i in range(8):
		await physics_frame
	actor.set_physics_process(false)
	actor.step_active = true
	actor.animator.state = &"Move"
	actor.animator.contacts = Vector2.ONE
	actor.footstep.connect(func(side: StringName, _position: Vector3, _normal: Vector3) -> void: events.append(side))
	var grounding := actor.grounding
	grounding.reset_contacts()
	grounding.has_authored_clearances = true
	grounding.authored_clearances = Vector2.ZERO
	actor.animator.contact_states = [false,false]
	grounding._process_modification_with_delta(1.0/60)
	if grounding.locked[0] or grounding.locked[1] or not events.is_empty():
		failures.append("Near-floor skin invented support or a footstep during declared flight")
	actor.animator.contact_states = [true,false]
	for i in range(3):
		grounding._process_modification_with_delta(1.0/60)
	if not grounding.locked[0] or grounding.locked[1] or events != [&"Left"]:
		failures.append("Genuine left contact failed to plant exactly once")
	actor.animator.contact_states = [false,false]
	grounding._process_modification_with_delta(1.0/60)
	if grounding.locked[0] or events != [&"Left"]:
		failures.append("Explicit toe-off retained a pin or invented another footstep")
	actor.animator.contact_states = [true,false]
	grounding.authored_clearances.x = .03
	grounding._process_modification_with_delta(1.0/60)
	if grounding.locked[0] or events != [&"Left"]:
		failures.append("Planned contact pinned or announced airborne skin")
	grounding.authored_clearances.x = 0.0
	grounding._process_modification_with_delta(1.0/60)
	if not grounding.locked[0] or events != [&"Left",&"Left"]:
		failures.append("A later genuine landing did not start a new support episode")
	grounding.reset_contacts()
	grounding.has_authored_clearances = true
	grounding.authored_clearances = Vector2.ZERO
	actor.animator.contact_states = []
	grounding._process_modification_with_delta(1.0/60)
	if not grounding.locked[0] or not grounding.locked[1]:
		failures.append("Legacy metadata lost geometric contact fallback")
	var report := {"status":"pass" if failures.is_empty() else "fail",
		"scope":"Actual grounded character: explicit flight near skin, one event per contact, toe-off unpin, airborne rejection, next landing and legacy fallback; not motion quality",
		"events":events,"legacy_pins":grounding.locked.duplicate(),"failures":failures}
	FileAccess.open("res://reports/contact_clock_contract.json",FileAccess.WRITE).store_string(JSON.stringify(report,"\t"))
	print("CONTACT_CLOCK_COMPLETE ", report)
	quit(0 if failures.is_empty() else 1)
