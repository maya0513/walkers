extends SceneTree
## Compare the reduced collision envelope with the full imported foot surface.
## This checks skin geometry, not the samples used by foot-floor correction.
var failures: Array[String] = []

func _initialize() -> void:
    _run.call_deferred()

func _run() -> void:
    var stage: Node3D = load("res://demo/main.tscn").instantiate()
    root.add_child(stage)
    stage.adapter.set_physics_process(false)
    var actor: HumanoidMotor = stage.player
    actor.presentation.set_process(false)
    var mesh: MeshInstance3D = actor._find_type(actor.visual,"MeshInstance3D")
    var full: Dictionary = {"Left":[],"Right":[]}
    for surface in range(mesh.mesh.get_surface_count()):
        var arrays := mesh.mesh.surface_get_arrays(surface)
        var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
        var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
        var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
        var count: int = weights.size()/vertices.size()
        for index in range(vertices.size()):
            if vertices[index].y > actor.config.character_height*.073:
                continue
            var bindings: Array = []
            var sides := Vector2.ZERO
            for slot in range(count):
                var at := index*count+slot
                if weights[at] <= .00001:
                    continue
                var bind: int = bones[at]
                var bone := actor.skeleton.find_bone(mesh.skin.get_bind_name(bind))
                if bone < 0:
                    bone = mesh.skin.get_bind_bone(bind)
                var name := actor.skeleton.get_bone_name(bone)
                if name.begins_with("Left"):
                    sides.x += weights[at]
                elif name.begins_with("Right"):
                    sides.y += weights[at]
                bindings.append({"bone":bone,"position":mesh.skin.get_bind_pose(bind)*vertices[index],"weight":weights[at]})
            full["Left" if sides.x > sides.y else "Right"].append(bindings)
    var directions: Array[Vector3] = [Vector3.LEFT,Vector3.RIGHT,Vector3.UP,Vector3.DOWN,Vector3.FORWARD,Vector3.BACK]
    for sample in range(64):
        var y := 1.-2.*(sample+.5)/64.
        var radius := sqrt(1.-y*y)
        var azimuth := sample*2.39996322972865
        directions.append(Vector3(radius*cos(azimuth),y,radius*sin(azimuth)))
    var maximum := 0.
    var samples := 0
    var snapshot := {}
    for path: String in ["addons/walkers/assets/humanoid.glb","addons/walkers/grounding.gd"]:
        snapshot[path] = FileAccess.get_sha256("res://"+path)
    for gait in ["Walk","Jog"]:
        actor.reset_at(Vector3(0,.005,5),0.)
        for frame in range(180):
            actor.set_move_intent(Vector3.FORWARD,1.4 if gait=="Walk" else 2.8)
            await physics_frame
            await process_frame
            if frame < 60 or frame % 8 != 0:
                continue
            var poses: Array = actor.pose_recorder.final_pose
            for side: String in ["Left","Right"]:
                var complete := PackedVector3Array()
                var reduced := PackedVector3Array()
                for bindings: Array in full[side]:
                    var point := Vector3.ZERO
                    for binding: Dictionary in bindings:
                        point += (poses[binding.bone]*binding.position)*float(binding.weight)
                    complete.append(point)
                for marker: Dictionary in actor.grounding._hull_markers[side]:
                    var point := Vector3.ZERO
                    for binding: Dictionary in marker.bindings:
                        point += (poses[binding.bone]*binding.position)*float(binding.weight)
                    reduced.append(point)
                for direction: Vector3 in directions:
                    var complete_support := -INF
                    var reduced_support := -INF
                    for point in complete:
                        complete_support = maxf(complete_support,point.dot(direction))
                    for point in reduced:
                        reduced_support = maxf(reduced_support,point.dot(direction))
                    maximum = maxf(maximum,complete_support-reduced_support)
                samples += 1
    if samples < 40:
        failures.append("insufficient evaluated envelope poses")
    if maximum > .0001:
        failures.append("reduced hull lost skin envelope by > .1mm")
    var report := {"input_sha256":snapshot,"maximum_directional_envelope_loss_m":maximum,
        "evaluated_foot_poses":samples,"support_directions_per_pose":directions.size(),
        "complete_foot_vertices":[full.Left.size(),full.Right.size()],
        "reduced_skin_markers":[actor.grounding._hull_markers.Left.size(),actor.grounding._hull_markers.Right.size()],
        "threshold_m":.0001,"failures":failures,
        "scope":"70 directions over evaluated Walk/Jog poses; verifies rigid-group pruning. It is separate from the full mesh terrain penetration oracle."}
    var file := FileAccess.open("res://reports/hull_envelope_validation.json",FileAccess.WRITE)
    file.store_string(JSON.stringify(report,"\t"))
    file.close()
    print("HULL_ENVELOPE ",JSON.stringify(report))
    quit(0 if failures.is_empty() else 1)
