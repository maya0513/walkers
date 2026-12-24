extends SceneTree
## Every-tick turn continuity, separately with and without terrain correction.
var actor: Godot100StyleCharacter
var rows: Array[Dictionary] = []
var recording := false
var checks := {}
var failures: Array[String] = []

func _initialize() -> void: call_deferred("run")

func check(name: String, ok: bool, value: Variant) -> void:
	checks[name] = {"pass":ok,"value":value}
	if not ok: failures.append(name)
	print("PASS " if ok else "FAIL ",name," ",value)

func capture() -> void:
	if not recording: return
	var sk := actor.skeleton
	var chest := sk.get_bone_global_pose(sk.find_bone("Chest")).affine_inverse()
	var row := {"state":String(actor.state),"points":{}}
	for side: String in ["Left","Right"]:
		for suffix: String in ["Foot","LowerLeg","Hand"]:
			var point := sk.get_bone_global_pose(sk.find_bone(side+suffix)).origin
			row.points[side+suffix] = chest*point if suffix=="Hand" else sk.global_transform*point
	rows.append(row)

func run() -> void:
	var floor_body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	collider.shape = BoxShape3D.new()
	collider.shape.size = Vector3(40,.2,40)
	floor_body.position.y = -.1
	floor_body.add_child(collider)
	root.add_child(floor_body)
	actor = load("res://addons/godot_100style/gray_humanoid.tscn").instantiate()
	root.add_child(actor)
	actor.skeleton.skeleton_updated.connect(capture)
	for degrees: float in [90,-90,179.99,-179.99]:
		for ik: bool in [false,true]:
			recording = false
			actor.teleport(Vector3(0,.025,0))
			actor.visual.rotation.y = 0
			actor.config.ik_enabled = ik
			for i in 25: await physics_frame
			rows.clear()
			recording = true
			var angle := deg_to_rad(degrees)
			for i in 140:
				actor.set_move_input(Vector3(sin(angle),0,cos(angle)))
				await physics_frame
			recording = false
			var label := ("Turn90" if absf(degrees)<100 else "Turn180")+("L" if degrees>0 else "R")+("_ik" if ik else "_raw")
			var turns: Array[Dictionary] = []
			for row: Dictionary in rows:
				if row.state.begins_with("Turn"): turns.append(row)
			check(label+"_coverage",turns.size()>=80,turns.size())
			var knee_step := 0.0
			var knee_second := 0.0
			var ankle_second := 0.0
			var hand_speed := 0.0
			for i in range(1,turns.size()):
				for side: String in ["Left","Right"]:
					var a: Dictionary = turns[i-1].points
					var b: Dictionary = turns[i].points
					knee_step = maxf(knee_step,b[side+"LowerLeg"].distance_to(a[side+"LowerLeg"]))
					hand_speed = maxf(hand_speed,b[side+"Hand"].distance_to(a[side+"Hand"])*60)
					if i<turns.size()-1:
						var c: Dictionary = turns[i+1].points
						knee_second = maxf(knee_second,(c[side+"LowerLeg"]-2*b[side+"LowerLeg"]+a[side+"LowerLeg"]).length())
						ankle_second = maxf(ankle_second,(c[side+"Foot"]-2*b[side+"Foot"]+a[side+"Foot"]).length())
			check(label+"_knee_step",knee_step<=.07,knee_step)
			check(label+"_knee_second_difference",knee_second<=.05,knee_second)
			check(label+"_ankle_second_difference",ankle_second<=.03,ankle_second)
			check(label+"_hand_chest_speed",hand_speed<=1.2,hand_speed)
			var exit_step := 0.0
			for i in range(1,rows.size()):
				if rows[i].state=="Move" and rows[i-1].state.begins_with("Turn"):
					for side: String in ["Left","Right"]:
						exit_step = maxf(exit_step,rows[i].points[side+"LowerLeg"].distance_to(rows[i-1].points[side+"LowerLeg"]))
			check(label+"_exit_to_walk",actor.state==&"Move" and exit_step<.08,exit_step)
			actor.set_move_input(Vector3.ZERO)
			for i in 150: await physics_frame
			check(label+"_settles",actor.state==&"Idle",actor.state)
	var report := {"status":"pass" if failures.is_empty() else "fail","failures":failures,"checks":checks,
		"asset_sha256":FileAccess.get_sha256("res://addons/godot_100style/assets/gray_humanoid.glb"),
		"grounding_sha256":FileAccess.get_sha256("res://addons/godot_100style/foot_targets.gd"),
		"method":"60 Hz final skeleton_updated poses: knee/ankle world continuity and hands relative to Chest. Four turns, IK on/off, walking exit and settling. Thresholds detect discontinuities; they do not establish aesthetics."}
	var file := FileAccess.open("res://reports/turn_stability_validation.json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t")+"\n")
	quit(0 if failures.is_empty() else 1)
